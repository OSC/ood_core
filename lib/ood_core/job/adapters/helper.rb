require 'shellwords'

module OodCore
  module Job
    module Adapters
      # @api private
      class Helper
        # Get the configured path to a command allowing overrides from bin_overrides
        # @param cmd [String] the desired command
        # @param bin_default [String] the default place to find cmd on the file system
        # @param bin_overrides [Hash<String, String>] commands associated with the full path to their replacement
        #   e.g. {'squeue' => '/usr/local/slurm/bin/squeue'}
        # @return [String] path to the configured command
        def self.bin_path(cmd, bin_default, bin_overrides)
          bin_overrides.fetch(cmd.to_s) { Pathname.new(bin_default.to_s).join(cmd.to_s).to_s }
        end
        
        # Gets a command that submits command on another host via ssh
        # @param submit_host [String] where to submit the command
        # @param cmd [String] the desired command to execute on another host
        # @param cmd_args [Array] arguments to the command specified above
        # @param strict_host_checking [Bool] whether to use strict_host_checking
        # @param env [Hash] env variables to be set w/ssh
        # @param bin_overrides [Hash<String, String>] an 'ssh' entry replaces the ssh executable
        #   e.g. {'ssh' => '/usr/local/bin/ssh'}
        # @param ssh_args [Array<#to_s>, nil] Arguments for ssh.
        #   When set they replace the default options, so strict_host_checking and OOD_SSH_PORT are ignored.
        #   The defaults are the arguments below, so start from them to keep the default behaviour.
        #     ['-p', '22', '-o', 'BatchMode=yes', '-o', 'UserKnownHostsFile=/dev/null', '-o', 'StrictHostKeyChecking=yes']
        #   The port is OOD_SSH_PORT when that is set, and StrictHostKeyChecking=no when strict_host_checking is false.
        #
        # @return cmd [String] command wrapped in ssh if submit_host is present
        # @return args [Array] command arguments including ssh_flags and original command
        def self.ssh_wrap(submit_host, cmd, cmd_args, strict_host_checking = true, env = {}, bin_overrides = {}, ssh_args = nil)
          return cmd, cmd_args if submit_host.to_s.empty?

          check_host = strict_host_checking ? "yes" : "no"

          # Have to OodCore::Job::Adapters::Helper.ssh_port instead of self.ssh_port due to test failure
          args = if ssh_args.nil?
                   ['-p', OodCore::Job::Adapters::Helper.ssh_port, '-o', 'BatchMode=yes',
                    '-o', 'UserKnownHostsFile=/dev/null', '-o', "StrictHostKeyChecking=#{check_host}"]
                 else
                   ssh_args.map(&:to_s)
                 end
          args.push("#{submit_host}")
          env.each { |key, value| args.push("export #{key}=#{Shellwords.escape(value.to_s)};") }

          ssh = bin_overrides.fetch('ssh', 'ssh')

          return ssh, args + [cmd] + cmd_args.map { |arg| Shellwords.escape(arg.to_s) }
        end

        # Allows for Non-Standard Port usage in ssh commands
        # To set ENV["OOD_SSH_PORT"], add assignment in /etc/ood/config/nginx_stage.yml
        def self.ssh_port
          return ENV["OOD_SSH_PORT"].nil? ? "22" : "#{ENV['OOD_SSH_PORT'].to_i.to_s}"
        end

      end
    end
  end
end
