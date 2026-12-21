require 'test_helper'
require 'ood_core/job/adapters/htcondor'

# ssh_args in the cluster config should reach ssh for every adapter that
# runs its commands over ssh, in place of the default ssh options.
class TestSshArgs < Minitest::Test
  include TestHelper

  # deliberately not the defaults, so the tests can tell the defaults were replaced
  SSH_ARGS = ['-p', '2222', '-o', 'BatchMode=no'].freeze

  # adapter => [the instance variable holding its Batch, a command to run]
  BATCH_ADAPTERS = {
    'flux'     => [:@flux,     'jobs'],
    'htcondor' => [:@htcondor, 'condor_q'],
    'lsf'      => [:@batch,    'bjobs'],
    'pbspro'   => [:@pbspro,   'qstat'],
    'psij'     => [:@psij,     'psij_cmd'],
    'sge'      => [:@batch,    'qstat'],
    'slurm'    => [:@slurm,    'squeue'],
    'torque'   => [:@pbs,      'qstat']
  }.freeze

  def setup
    # building an HTCondor Batch otherwise runs condor_version
    OodCore::Job::Adapters::HTCondor::Batch.any_instance.stubs(:get_htcondor_version).returns(Gem::Version.new('24.0.0'))
  end

  # torque requires a host, and the other adapters don't mind one
  def build_adapter(adapter, config = {})
    OodCore::Job::Factory.build(
      { adapter: adapter, host: 'batch.osc.edu', submit_host: 'owens.osc.edu', ssh_args: SSH_ARGS }.merge(config)
    )
  end

  BATCH_ADAPTERS.each do |adapter, (batch_ivar, command)|
    define_method("test_#{adapter}_runs_ssh_with_ssh_args") do
      batch = build_adapter(adapter).instance_variable_get(batch_ivar)

      Open3.expects(:capture3).with { |_env, cmd, *args|
        cmd == 'ssh' && args.take(5) == SSH_ARGS + ['owens.osc.edu']
      }.returns(['', '', exit_success])
      batch.send(:call, command)
    end
  end

  def test_linux_host_runs_ssh_with_ssh_args
    launcher = build_adapter('linux_host', singularity_image: '/dev/null').instance_variable_get(:@launcher)

    assert_equal(['ssh', '-t'] + SSH_ARGS + ["#{launcher.username}@owens.osc.edu", 'true'],
                 launcher.send(:ssh_cmd, 'owens.osc.edu', ['true']))
  end

  def test_systemd_runs_ssh_with_ssh_args_in_place_of_keyfile
    stub_etc
    launcher = build_adapter('systemd', ssh_keyfile: '~/.ssh/my_key').instance_variable_get(:@launcher)

    assert_equal(['ssh', '-t'] + SSH_ARGS + ['me@owens.osc.edu', 'true'],
                 launcher.send(:ssh_cmd, 'owens.osc.edu', ['true']))
  end
end
