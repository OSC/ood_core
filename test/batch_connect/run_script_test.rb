require 'test_helper'
require 'ood_core/batch_connect/templates/vnc'

class BatchConnectRunScriptTest < Minitest::Test
  def template(context = {})
    OodCore::BatchConnect::Template.new({ work_dir: '/tmp' }.merge(context))
  end

  def test_makes_script_file_executable_before_running_it
    script = template(script_file: './script with spaces.sh').to_s

    assert_includes(script, "chmod +x \"./script with spaces.sh\"\n\"./script with spaces.sh\" &")
  end

  def test_default_script_file
    assert_includes(template.to_s, "chmod +x \"./script.sh\"\n\"./script.sh\" &")
  end

  def test_timeout_wraps_script
    script = template(script_file: './script.sh', timeout: '30').to_s

    assert_includes(script, "chmod +x \"./script.sh\"\ntimeout 30 \"./script.sh\" &")
  end

  def test_vnc_preserves_display_environment
    script = OodCore::BatchConnect::Templates::VNC.new(
      work_dir: '/tmp',
      script_file: './script.sh'
    ).to_s

    assert_includes(script, "chmod +x \"./script.sh\"\nDISPLAY=:${display} \"./script.sh\" &")
  end
end
