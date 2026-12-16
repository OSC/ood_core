require 'test_helper'
require 'ood_core/batch_connect/templates/vnc'

class BatchConnectRunScriptTest < Minitest::Test
  def template(context = {})
    OodCore::BatchConnect::Template.new({ work_dir: '/tmp' }.merge(context))
  end

  def test_makes_script_file_executable_before_running_it
    script = template(script_file: './script with spaces.sh').to_s

    assert_includes(
      script,
      "bash -c '[[ -x \"$1\" ]] || chmod +x \"$1\"; exec \"$1\"' -- \"./script with spaces.sh\" &"
    )
  end

  def test_timeout_wraps_executable_script
    script = template(script_file: './script.sh', timeout: '30').to_s

    assert_includes(
      script,
      "bash -c '[[ -x \"$1\" ]] || chmod +x \"$1\"; exec timeout 30 \"$1\"' -- \"./script.sh\" &"
    )
  end

  def test_custom_run_script_does_not_change_permissions
    script = template(run_script: 'custom-command').to_s

    assert_includes(script, 'custom-command &')
    refute_includes(script, 'chmod +x')
  end

  def test_vnc_preserves_display_environment
    script = OodCore::BatchConnect::Templates::VNC.new(
      work_dir: '/tmp',
      script_file: './script.sh'
    ).to_s

    assert_includes(
      script,
      "DISPLAY=:${display} bash -c '[[ -x \"$1\" ]] || chmod +x \"$1\"; exec \"$1\"' -- \"./script.sh\" &"
    )
  end
end
