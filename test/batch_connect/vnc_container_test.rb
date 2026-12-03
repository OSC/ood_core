require 'test_helper'
require 'ood_core/batch_connect/templates/vnc_container'
require 'open3'
require 'tmpdir'

# The VNC server runs inside an apptainer/singularity instance, so stopping
# it has to happen inside the instance too (ood_core#931). Sites can also pin
# vncserver/vncpasswd to full paths inside the container so a user's PATH
class BatchConnectVNCContainerTest < Minitest::Test
  def template(context = {})
    OodCore::BatchConnect::Templates::VNC_Container.new({ work_dir: '/tmp' }.merge(context))
  end

  def test_defaults_can_be_overridden_by_environment
    script = template.to_s

    assert_includes(script, '${VNCSERVER_CMD:-vncserver} -log')
    assert_includes(script, '${VNCSERVER_CMD:-vncserver} -kill')
    assert_includes(script, '${VNCPASSWD_CMD:-vncpasswd} -f')
  end

  def test_context_sets_full_paths_everywhere
    script = template(
      vncserver_cmd: '/opt/TurboVNC/bin/vncserver',
      vncpasswd_cmd: '/opt/TurboVNC/bin/vncpasswd'
    ).to_s

    # vnc_clean runs in the startup loop and in clean_up, plus --help and
    # the start itself, plus the up-front check and its error message.
    assert_equal(6, script.scan('/opt/TurboVNC/bin/vncserver').length)
    assert_equal(1, script.scan('/opt/TurboVNC/bin/vncpasswd').length)
  end

  def test_no_bare_vnc_commands_are_left
    script = template(vncserver_cmd: 'VNCSERVER', vncpasswd_cmd: 'VNCPASSWD').to_s
    code = script.lines.reject { |line| line.strip.start_with?('#') }.join

    refute_match(/\bvncserver\b/, code)
    refute_match(/\bvncpasswd\b/, code)
  end

  def test_clean_script_kills_vnc_inside_the_container
    script = template.send(:clean_script)

    assert_includes(script, 'singularity exec instance://')
    refute_match(/&&\s+vncserver -kill/, script)
  end

  def test_clean_script_uses_configured_container_command
    script = template(container_command: 'apptainer').send(:clean_script)

    assert_includes(script, 'apptainer exec instance://')
    refute_includes(script, 'singularity exec instance://')
  end

  def test_clean_script_stops_the_instance_after_killing_vnc
    script = template.send(:clean_script)

    assert_operator(script.index('vncserver} -kill'), :<, script.index('instance stop'))
  end

  # The kill used to happen twice: once from vnc_clean and again from a
  # second line, which then errored because the pid file was already gone.
  def test_clean_script_kills_once
    script = template.send(:clean_script)

    assert_equal(1, script.scan('vncserver} -kill').length)
  end

  # vncserver -list inside the instance reports PIDs from the instance's PID
  # namespace, which mean nothing to kill -0 on the host. Kill by display.
  def test_cleanup_kills_only_this_jobs_display
    Dir.mktmpdir do |dir|
      container = fake_container(dir)
      tpl = template(container_command: container)
      cleanup = tpl.send(:vnc_clean)

      _out, status = Open3.capture2('bash', '-c', "display=2\n#{cleanup}")

      assert(status.success?)
      assert_equal(
        "exec instance://#{tpl.instance_variable_get(:@instance_name)} vncserver -kill :2\n",
        File.read("#{container}.calls")
      )
    end
  end

  # $VNCSERVER_CMD set but not exported must still be the command that
  # runs inside the container, not whatever `vncserver` is first on PATH.
  def test_cleanup_uses_the_configured_command_even_when_not_exported
    Dir.mktmpdir do |dir|
      container = fake_container(dir)
      tpl = template(container_command: container)
      cleanup = tpl.send(:vnc_clean)

      script = <<~BASH
        VNCSERVER_CMD="/opt/TurboVNC/bin/vncserver"
        display=2
        #{cleanup}
      BASH
      _out, status = Open3.capture2('bash', '-c', script)

      assert(status.success?)
      assert_equal(
        "exec instance://#{tpl.instance_variable_get(:@instance_name)} /opt/TurboVNC/bin/vncserver -kill :2\n",
        File.read("#{container}.calls")
      )
    end
  end

  # display is only set once the server has started, so cleanup in the
  # startup loop or after a failed start must not touch the container.
  def test_cleanup_does_nothing_before_the_server_starts
    Dir.mktmpdir do |dir|
      container = fake_container(dir)
      cleanup = template(container_command: container).send(:vnc_clean)

      Open3.capture2('bash', '-c', cleanup)

      refute(File.exist?("#{container}.calls"))
    end
  end

  private

  # A stand-in container command that records how it was called.
  def fake_container(dir)
    path = File.join(dir, 'container')
    File.write(path, <<~BASH)
      #!/bin/bash
      echo "$*" >> "#{path}.calls"
    BASH
    File.chmod(0o755, path)
    path
  end
end
