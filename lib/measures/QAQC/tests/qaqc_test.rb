require 'openstudio'
require 'minitest/autorun'
require 'tmpdir'
require_relative '../measure' unless defined?(QAQC)

class QAQCMeasureTest < Minitest::Test
  def test_arguments_expose_standard_checklists_and_reporting_options
    measure = QAQC.new
    arguments = measure.arguments
    names = arguments.map(&:name)

    assert_equal(
      ['target_standard', 'run_qa', 'run_qc_basic', 'run_ashrae_90_1', 'run_calibration',
       'run_benchmark', 'benchmark_sql_path', 'comparison_mode', 'report_format'],
      names
    )
    target_standard = arguments.find { |argument| argument.name == 'target_standard' }
    assert_equal('90.1-2019', target_standard.defaultValueAsString)
    expected_standards = OpenstudioStandards::CreateTypical.get_doe_templates(false).to_a.sort
    assert_equal(['None'] + expected_standards, target_standard.choiceValues.to_a)
    comparison_mode = arguments.find { |argument| argument.name == 'comparison_mode' }
    assert_equal('relative', comparison_mode.defaultValueAsString)
    assert_equal(['Relative screening', 'Strict reference matching'], comparison_mode.choiceValueDisplayNames.to_a)
    assert_equal('html', arguments.find { |argument| argument.name == 'report_format' }.defaultValueAsString)
    assert(arguments.find { |argument| argument.name == 'run_qa' }.defaultValueAsBool)
    assert(arguments.find { |argument| argument.name == 'run_qc_basic' }.defaultValueAsBool)
    refute(arguments.find { |argument| argument.name == 'run_ashrae_90_1' }.defaultValueAsBool)
    refute(arguments.find { |argument| argument.name == 'run_calibration' }.defaultValueAsBool)
    refute(arguments.find { |argument| argument.name == 'run_benchmark' }.defaultValueAsBool)
    assert_equal('', arguments.find { |argument| argument.name == 'benchmark_sql_path' }.defaultValueAsString)
    assert_equal('Benchmark SQL File', arguments.find { |argument| argument.name == 'benchmark_sql_path' }.displayName)
  end

  def test_runner_argument_values_can_be_normalized_by_name
    measure = QAQC.new
    arguments = measure.arguments
    runner = OpenStudio::Measure::OSRunner.new(OpenStudio::WorkflowJSON.new)
    argument_map = OpenStudio::Measure.convertOSArgumentVectorToMap(arguments)

    values = runner.getArgumentValues(arguments, argument_map).each_with_object({}) do |(key, value), result|
      result[key.to_s] = value
    end

    assert_equal('90.1-2019', values['target_standard'])
    assert_equal(true, values['run_qa'])
    assert_equal(true, values['run_qc_basic'])
    assert_equal('relative', values['comparison_mode'])
  end

  def test_combined_readiness_and_alignment_actual_specs
    runner_class = OpenstudioStandards::QAQC::QAQCRunner

    model = OpenStudio::Model::Model.new
    runner = runner_class.new(model: model)
    combined = QAQC.new.send(
      :combined_checklist_specs,
      runner,
      ['model_readiness', 'reference_alignment'],
      '90.1-2019'
    )
    methods = combined.map { |spec| spec[:method] || spec['method'] }
    assert_equal(methods.uniq, methods)

    %i[check_interior_lighting check_hvac_efficiency].each do |method_name|
      spec = combined.find { |item| (item[:method] || item['method']) == method_name }
      assert spec, "Missing #{method_name}"
      kwargs = spec[:kwargs] || spec['kwargs'] || {}
      assert_equal(true, kwargs[:standard_comparison])
    end
  end

  def test_combined_simulation_and_benchmark_actual_specs
    runner_class = OpenstudioStandards::QAQC::QAQCRunner

    model = OpenStudio::Model::Model.new
    runner = runner_class.new(model: model)
    combined = QAQC.new.send(
      :combined_checklist_specs,
      runner,
      ['simulation_review', 'benchmark_comparison'],
      '90.1-2019'
    )
    methods = combined.map { |spec| spec[:method] || spec['method'] }
    assert_equal(methods.uniq, methods)
    benchmark_methods = runner_class.checklist_specs('benchmark_comparison', target_standard: '90.1-2019')
                                    .map { |spec| spec[:method] }
    assert_equal([:check_heating_cooling_peak_demand, :check_eui, :check_eui_by_end_use], benchmark_methods)
    assert_empty(benchmark_methods - methods)
  end

  def test_run_benchmark_selected_requires_benchmark_sql_path
    measure = QAQC.new
    runner = OpenStudio::Measure::OSRunner.new(OpenStudio::WorkflowJSON.new)
    runner.setLastOpenStudioModel(OpenStudio::Model::Model.new)

    argument_map = measure_argument_map(measure, {
      'run_qa' => false,
      'run_qc_basic' => false,
      'run_ashrae_90_1' => false,
      'run_calibration' => false,
      'run_benchmark' => true,
      'benchmark_sql_path' => ''
    })

    Dir.mktmpdir('qaqc-measure-test') do |run_dir|
      start_dir = Dir.pwd
      begin
        Dir.chdir(run_dir)
        returned = measure.run(runner, argument_map)
        assert_equal(false, returned)
      ensure
        Dir.chdir(start_dir)
      end
    end

    assert(runner.result.errors.any? { |error| error.logMessage.include?('Benchmark SQL File') })
  end

  def test_run_readiness_with_alignment_records_each_check_once
    measure = QAQC.new
    runner = OpenStudio::Measure::OSRunner.new(OpenStudio::WorkflowJSON.new)
    runner.setLastOpenStudioModel(OpenStudio::Model::Model.new)
    argument_map = measure_argument_map(measure, {
      'run_qc_basic' => false,
      'run_ashrae_90_1' => true
    })

    Dir.mktmpdir('qaqc-measure-test') do |run_dir|
      Dir.chdir(run_dir) do
        assert(measure.run(runner, argument_map))
        assert(File.file?(File.join(run_dir, 'report.html')))
      end
    end

    runner_class = OpenstudioStandards::QAQC::QAQCRunner
    specs = %w[model_readiness reference_alignment].flat_map do |name|
      runner_class.checklist_specs(name, target_standard: '90.1-2019')
    end
    names = runner.result.stepValues.select { |value| value.name.match?(/\Aqaqc_check_\d+_name\z/) }
    assert_equal(specs.map { |spec| spec[:method] }.uniq.size, names.size)
  end

  def test_run_calibration_without_sql_or_bills_records_skip_and_succeeds
    measure = QAQC.new
    runner = OpenStudio::Measure::OSRunner.new(OpenStudio::WorkflowJSON.new)
    model = OpenStudio::Model::Model.new
    runner.setLastOpenStudioModel(model)

    argument_map = measure_argument_map(measure, {
      'run_qa' => false,
      'run_qc_basic' => false,
      'run_ashrae_90_1' => false,
      'run_calibration' => true
    })

    Dir.mktmpdir('qaqc-measure-test') do |run_dir|
      start_dir = Dir.pwd
      begin
        Dir.chdir(run_dir)
        assert_equal(true, measure.run(runner, argument_map))
        assert(File.file?(File.join(run_dir, 'report.html')))
      ensure
        Dir.chdir(start_dir)
      end
    end

    assert_equal('Success', runner.result.value.valueName)
    assert(runner.result.errors.empty?)
    assert(runner.result.info.any? { |message| message.logMessage.include?('skipped') })
  end

  private

  def measure_argument_map(measure, overrides)
    arguments = measure.arguments
    argument_map = OpenStudio::Measure.convertOSArgumentVectorToMap(arguments)
    overrides.each do |name, value|
      argument = arguments.find { |item| item.name == name }.clone
      assert(argument.setValue(value), "Could not set #{name}")
      argument_map[name] = argument
    end
    argument_map
  end
end
