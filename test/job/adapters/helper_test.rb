require 'ood_core/job/adapters/helper'

class HelperTest < Minitest::Test

  def helper
    OodCore::Job::Adapters::Helper
  end

  def ssh_prefix(host = 'owens.osc.edu', check = 'yes')
    ['-p', '22', '-o', 'BatchMode=yes', '-o', 'UserKnownHostsFile=/dev/null',
     '-o', "StrictHostKeyChecking=#{check}", host]
  end

  def test_ssh_wrap_escapes_shell_metacharacters
    cmd, args = helper.ssh_wrap('owens.osc.edu', 'bsub', ['-R', 'select[mem>4000]'])

    assert_equal('ssh', cmd)
    assert_equal(ssh_prefix + ['bsub', '-R', 'select\[mem\>4000\]'], args)
  end

  def test_ssh_wrap_escapes_semicolons
    _cmd, args = helper.ssh_wrap('owens.osc.edu', 'sbatch', ['-J', 'name; rm -rf /tmp/x'])

    assert_includes(args, 'name\;\ rm\ -rf\ /tmp/x')
  end

  def test_ssh_wrap_escapes_env_values_with_spaces
    _cmd, args = helper.ssh_wrap('owens.osc.edu', 'sbatch', [], true, { 'FOO' => 'bar baz' })

    assert_includes(args, 'export FOO=bar\ baz;')
  end

  def test_ssh_wrap_does_not_escape_without_submit_host
    cmd, args = helper.ssh_wrap('', 'bsub', ['-R', 'select[mem>4000]'])

    assert_equal('bsub', cmd)
    assert_equal(['-R', 'select[mem>4000]'], args)
  end

  def test_ssh_wrap_uses_ssh_from_bin_overrides
    cmd, args = helper.ssh_wrap('owens.osc.edu', 'sbatch', ['-J', 'job'], true, {}, { 'ssh' => '/opt/ssh/bin/ssh' })

    assert_equal('/opt/ssh/bin/ssh', cmd)
    assert_equal(ssh_prefix + ['sbatch', '-J', 'job'], args)
  end

  def test_ssh_wrap_ignores_bin_overrides_for_other_commands
    cmd, _args = helper.ssh_wrap('owens.osc.edu', 'sbatch', [], true, {}, { 'sbatch' => '/opt/slurm/bin/sbatch' })

    assert_equal('ssh', cmd)
  end

  def test_ssh_wrap_ignores_ssh_override_without_submit_host
    cmd, args = helper.ssh_wrap('', 'sbatch', ['-J', 'job'], true, {}, { 'ssh' => '/opt/ssh/bin/ssh' })

    assert_equal('sbatch', cmd)
    assert_equal(['-J', 'job'], args)
  end

  def test_ssh_wrap_replaces_default_options_with_ssh_args
    # YAML reads an unquoted port as an Integer
    cmd, args = helper.ssh_wrap('owens.osc.edu', 'sbatch', ['-J', 'job'], false, {}, {}, ['-p', 2222, '-o', 'BatchMode=no'])

    assert_equal('ssh', cmd)
    assert_equal(['-p', '2222', '-o', 'BatchMode=no', 'owens.osc.edu', 'sbatch', '-J', 'job'], args)
  end

  def test_ssh_wrap_with_the_documented_default_ssh_args_matches_no_ssh_args
    defaults = ['-p', '22', '-o', 'BatchMode=yes', '-o', 'UserKnownHostsFile=/dev/null', '-o', 'StrictHostKeyChecking=yes']

    assert_equal(helper.ssh_wrap('owens.osc.edu', 'sbatch', []), helper.ssh_wrap('owens.osc.edu', 'sbatch', [], true, {}, {}, defaults))
  end

  def test_ssh_wrap_passes_no_options_when_ssh_args_is_empty
    _cmd, args = helper.ssh_wrap('owens.osc.edu', 'sbatch', [], true, {}, {}, [])

    assert_equal(['owens.osc.edu', 'sbatch'], args)
  end
end
