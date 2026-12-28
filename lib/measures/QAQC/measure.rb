# *******************************************************************************
# OpenStudio(R), Copyright (c) Alliance for Sustainable Energy, LLC.
# See also https://openstudio.net/license
# *******************************************************************************

require 'openstudio-standards'

class QAQC < OpenStudio::Measure::ReportingMeasure
  def name
    'QAQC'
  end

  def description
    'Runs the OpenStudio Standards QAQC checks selected for the model and creates a structured QAQC report.'
  end

  def modeler_description
    'Select model readiness, simulation review, 90.1 reference alignment, utility-bill calibration, and benchmark comparison checklists. Standard-dependent checks use the selected target standard. Checks that need simulation results are skipped when matching SQL results are unavailable. Benchmark comparisons use a separately supplied benchmark SQL file and never run a benchmark simulation. To collect QAQC-specific simulation outputs, use QAQCRunner#prepare_simulation_outputs before running the simulation.'
  end

  def arguments(_model = nil)
    args = OpenStudio::Measure::OSArgumentVector.new

    target_standard_values = OpenStudio::StringVector.new
    target_standard_display_names = OpenStudio::StringVector.new
    target_standard_values << 'None'
    target_standard_display_names << 'No target standard'
    OpenstudioStandards::CreateTypical.get_doe_templates(false).to_a.sort.each do |standard_name|
      target_standard_values << standard_name
      target_standard_display_names << standard_name
    end
    target_standard = OpenStudio::Measure::OSArgument.makeChoiceArgument(
      'target_standard',
      target_standard_values,
      target_standard_display_names,
      true
    )
    target_standard.setDisplayName('Target Standard / Template')
    target_standard.setDescription('Standard/template used by standard-dependent checks. Select No target standard to skip checks requiring a target standard.')
    target_standard.setDefaultValue(target_standard_values.include?('90.1-2019') ? '90.1-2019' : 'None')
    args << target_standard

    checklist_arguments.each do |argument_name, checklist|
      argument = OpenStudio::Measure::OSArgument.makeBoolArgument(argument_name, true)
      argument.setDisplayName({
        'model_readiness' => 'Run Model Readiness Checks',
        'simulation_review' => 'Run Simulation Review Checks',
        'reference_alignment' => 'Run Reference Alignment Checks',
        'utility_bill_calibration' => 'Run Utility-Bill Calibration Checks',
        'benchmark_comparison' => 'Run Benchmark Comparison Checks'
      }.fetch(checklist))
      argument.setDescription({
        'model_readiness' => 'Check model inputs and configuration before simulation.',
        'simulation_review' => 'Check simulation results and model performance. Results requiring SQL are skipped if simulation results are unavailable.',
        'reference_alignment' => 'Compare applicable model features with the selected reference standard. Select a 90.1 vintage as the target standard.',
        'utility_bill_calibration' => 'Compare simulation results to utility bills attached to the model.',
        'benchmark_comparison' => 'Compare the model with separately simulated benchmark SQL results. This option never runs a benchmark simulation.'
      }.fetch(checklist))
      argument.setDefaultValue(['model_readiness', 'simulation_review'].include?(checklist))
      args << argument
    end

    benchmark_sql = OpenStudio::Measure::OSArgument.makeStringArgument('benchmark_sql_path', false)
    benchmark_sql.setDisplayName('Benchmark SQL File')
    benchmark_sql.setDescription('Path to the eplusout.sql file from a separately completed and compatible benchmark simulation. Required when benchmark comparison is selected. This measure does not simulate the benchmark.')
    benchmark_sql.setDefaultValue('')
    args << benchmark_sql

    comparison_modes = OpenStudio::StringVector.new
    comparison_modes << 'relative'
    comparison_modes << 'strict'
    comparison_mode_display_names = OpenStudio::StringVector.new
    comparison_mode_display_names << 'Relative screening'
    comparison_mode_display_names << 'Strict reference matching'
    comparison_mode = OpenStudio::Measure::OSArgument.makeChoiceArgument(
      'comparison_mode',
      comparison_modes,
      comparison_mode_display_names,
      true
    )
    comparison_mode.setDisplayName('90.1 Comparison Mode')
    comparison_mode.setDescription('Relative mode treats deviations as reasonableness findings. Strict mode compares numeric values to reference targets using the QAQC default 0.1% tolerance; neither mode establishes code compliance.')
    comparison_mode.setDefaultValue('relative')
    args << comparison_mode

    report_formats = OpenStudio::StringVector.new
    report_formats << 'html'
    report_formats << 'both'
    report_format = OpenStudio::Measure::OSArgument.makeChoiceArgument('report_format', report_formats, true)
    report_format.setDisplayName('Report Format')
    report_format.setDescription('Write an HTML report, or both HTML and Markdown reports.')
    report_format.setDefaultValue('html')
    args << report_format

    args
  end

  def run(runner, user_arguments)
    super(runner, user_arguments)
    return false unless runner.validateUserArguments(arguments, user_arguments)

    unless defined?(OpenstudioStandards::QAQC::QAQCRunner)
      runner.registerError('The installed openstudio-standards gem does not provide QAQCRunner. Install a version that includes the structured QAQC module.')
      return false
    end

    model_optional = runner.lastOpenStudioModel
    if model_optional.empty?
      runner.registerError('Cannot find the model to check.')
      return false
    end
    model = model_optional.get

    args = runner.getArgumentValues(arguments, user_arguments).each_with_object({}) do |(key, value), values|
      values[key.to_s] = value
    end
    target_standard = args['target_standard']
    target_standard = nil if target_standard == 'None'
    selected_checklists = checklist_arguments.filter_map do |argument_name, checklist|
      checklist if args[argument_name]
    end
    sql_optional = runner.lastEnergyPlusSqlFile
    sql = sql_optional.empty? ? nil : sql_optional.get
    benchmark_sql = nil
    begin
      runner_class = OpenstudioStandards::QAQC::QAQCRunner
      unless runner_class.respond_to?(:checklist_specs) &&
             runner_class.public_instance_methods.include?(:run_checks) &&
             runner_class.const_defined?(:CHECKLISTS)
        runner.registerError('The installed openstudio-standards gem does not provide the canonical QAQC checklist API. Install a version that supports model_readiness, simulation_review, reference_alignment, utility_bill_calibration, and benchmark_comparison.')
        return false
      end
      canonical_checklists = runner_class.const_get(:CHECKLISTS)
      unsupported_checklists = selected_checklists.reject { |checklist| canonical_checklists.include?(checklist) }
      unless unsupported_checklists.empty?
        runner.registerError("The installed QAQCRunner does not support canonical checklists: #{unsupported_checklists.join(', ')}.")
        return false
      end
      if !target_standard.nil? && !Standard::STANDARDS_LIST.key?(target_standard)
        runner.registerError("Unknown target standard: #{target_standard}.")
        return false
      end
      if selected_checklists.empty?
        runner.registerError('Select at least one QAQC checklist.')
        return false
      end
      if selected_checklists.include?('reference_alignment') && (target_standard.nil? || !target_standard.match?(/\A90\.1-\d{4}\z/))
        runner.registerError('The reference alignment checklist requires a 90.1 vintage in Target Standard.')
        return false
      end
      benchmark_sql_path = args['benchmark_sql_path'].to_s.strip
      if selected_checklists.include?('benchmark_comparison')
        if benchmark_sql_path.empty?
          runner.registerError('The benchmark comparison checklist requires Benchmark SQL File; this measure does not simulate benchmarks.')
          return false
        end
        unless File.file?(benchmark_sql_path)
          runner.registerError("Cannot find benchmark SQL file: #{benchmark_sql_path}")
          return false
        end
        if sql.nil?
          runner.registerError('The benchmark comparison checklist requires SQL results for the model under review.')
          return false
        end
        begin
          benchmark_sql = OpenStudio::SqlFile.new(OpenStudio::Path.new(benchmark_sql_path))
        rescue RuntimeError => e
          runner.registerError("Could not open benchmark SQL file #{benchmark_sql_path}: #{e.message}")
          return false
        end
        unless benchmark_sql.connectionOpen
          runner.registerError("Could not open benchmark SQL file: #{benchmark_sql_path}")
          return false
        end
      end
      model.setSqlFile(sql) unless sql.nil?
      qaqc_runner = runner_class.new(
        model: model,
        sql: sql,
        benchmark_sql: benchmark_sql,
        comparison_mode: args['comparison_mode'].to_sym
      )

      runner.registerInitialCondition("Running QAQC checklists: #{selected_checklists.join(', ')}.")
      specs = combined_checklist_specs(qaqc_runner, selected_checklists, target_standard)
      qaqc_runner.run_checks(specs)

      results = qaqc_runner.check_results
      results.each_with_index do |result, index|
        runner.registerValue("qaqc_check_#{index + 1}_name", result.name.to_s)
        runner.registerValue("qaqc_check_#{index + 1}_status", result.status.to_s)
        runner.registerValue("qaqc_check_#{index + 1}_flag_count", result.flags.size)
        runner.registerInfo("#{result.name}: #{result.status} (#{result.flags.size} findings).")
        result.flags.each do |flag|
          message = "#{result.name} [#{flag.severity.to_s.upcase}]"
          message += " (#{flag.object_name})" unless flag.object_name.nil? || flag.object_name.empty?
          message += ": #{flag.message}"
          message += " Fix: #{flag.fix}" unless flag.fix.nil? || flag.fix.to_s.strip.empty?
          if [:error, :warning].include?(flag.severity)
            runner.registerWarning(message)
          else
            runner.registerInfo(message)
          end
        end
      end

      report_path = File.join(Dir.pwd, 'report')
      output_paths = qaqc_runner.create_report(
        name: 'QAQC Results',
        output_format: args['report_format'].to_sym,
        output_path: report_path,
        reference_standard: target_standard
      )
      runner.registerFinalCondition("Ran #{results.size} QAQC checks and generated #{output_paths.values.join(' and ')}.")
      true
    ensure
      sql.close unless sql.nil?
      benchmark_sql.close unless benchmark_sql.nil?
    end
  end

  private

  def checklist_arguments
    {
      'run_qa' => 'model_readiness',
      'run_qc_basic' => 'simulation_review',
      'run_ashrae_90_1' => 'reference_alignment',
      'run_calibration' => 'utility_bill_calibration',
      'run_benchmark' => 'benchmark_comparison'
    }
  end

  def combined_checklist_specs(qaqc_runner, selected_checklists, target_standard)
    runner_class = qaqc_runner.class
    unless runner_class.respond_to?(:checklist_specs)
      raise ArgumentError, 'The installed QAQCRunner does not provide canonical checklist_specs.'
    end

    combined = []
    positions = {}
    selected_checklists.each do |checklist|
      specs = runner_class.checklist_specs(checklist, target_standard: target_standard)
      raise ArgumentError, "Canonical checklist #{checklist} returned no QAQC specs." if specs.nil? || specs.empty?

      specs.each do |spec|
        method_name = spec[:method] || spec['method']
        raise ArgumentError, "QAQC checklist #{checklist} returned a spec without a check method." if method_name.nil?

        if checklist == 'reference_alignment' && positions.key?(method_name)
          combined[positions[method_name]] = spec
        elsif !positions.key?(method_name)
          positions[method_name] = combined.length
          combined << spec
        end
      end
    end

    combined
  end

end

QAQC.new.registerWithApplication
