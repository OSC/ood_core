require "ood_core/refinements/hash_extensions"

module OodCore
  module BatchConnect
    # A template class that renders a batch script designed to facilitate
    # external connections to the running job
    class Template
      using Refinements::HashExtensions
      using Refinements::ArrayExtensions

      # The context used to render this template
      # @return [Hash] context hash
      attr_reader :context

      # @param context [#to_h] the context used to render the template
      # @option context [#to_s] :work_dir Working directory for batch script
      # @option context [#to_s] :conn_file ("connection.yml") The file that
      #   holds connection information
      # @option context [#to_sym, Array<#to_sym>] :conn_params ([]) A list of
      #   connection parameters added to the connection file (`:host`, `:port`,
      #   and `:password` will always exist)
      # @option context [#to_s] :bash_helpers ("...") Bash helper methods
      # @option context [#to_i] :min_port (2000) Minimum port used when looking
      #   for available port
      # @option context [#to_i] :max_port (65535) Maximum port used when
      #   looking for available port
      # @option context [#to_i] :password_size (32) Length of randomly generated
      #   password
      # @option context [#to_s] :header ("") Shell code prepended at the top of
      #   the script body
      # @option context [#to_s] :footer ("") Shell code appended at the bottom
      #   of the script body
      # @option context [#to_s] :script_wrapper ("%s") Bash code that wraps
      #   around the body of the template script (use `%s` to interpolate the
      #   body)
      # @option context [#to_s] :set_host ("host=$(hostname)") Bash code used
      #   to set the `host` environment variable used for connection
      #   information
      # @option context [#to_s] :before_script ("...") Bash code run before the
      #   main script is forked off
      # @option context [#to_s] :before_file ("before.sh") Path to script that
      #   is sourced before main script is forked (assumes you don't modify
      #   `:before_script`)
      # @option context [#to_s] :run_script ("...") Bash code that is forked
      #   off and treated as the main script
      # @option context [#to_s] :script_file ("./script.sh") Path to script
      #   that is forked as the main scripta (assumes you don't modify
      #   `:run_script`)
      # @option context [#to_s] :timeout ("") Timeout the main script in
      #   seconds, if empty then let script run for full walltime (assumes you
      #   don't modify `:run_script`)
      # @option context [#to_s] :clean_script ("...") Bash code run during
      #   clean up after job finishes
      # @option context [#to_s] :clean_file ("clean.sh") Path to script that is
      #   sourced during clean up (assumes you don't modify `:clean_script`)
      def initialize(context = {})
        @context = context.to_h.compact.symbolize_keys
        raise ArgumentError, "No work_dir specified. Missing argument: work_dir" unless context.include?(:work_dir)
      end

      # Render this template as string
      # @return [String] rendered template
      def to_s
        <<-EOT.gsub(/^ {10}/, '')
          #{header}
          #{script_wrapper}
          #{footer}
        EOT
      end

      protected
        def password_size
          context.fetch(:password_size, 8).to_i
        end

        def min_port
          context.fetch(:min_port, 2000).to_i
        end

        def max_port
          context.fetch(:max_port, 65535).to_i
        end

      private
        # Working directory that batch script runs in
        def work_dir
          context.fetch(:work_dir).to_s
        end

        # The file that holds the connection information in yaml format
        def conn_file
          context.fetch(:conn_file, "connection.yml").to_s
        end

        # The parameters to include in the connection file
        def conn_params
          conn_params = Array.wrap(context.fetch(:conn_params, [])).map(&:to_sym)
          (conn_params + [:host, :port, :password]).uniq
        end

        # Bash script used to define the `host` environment variable
        def set_host
          context.fetch(:set_host, "host=$(hostname)").to_s
        end

        # Helper methods used in the bash scripts
        def bash_helpers
          context.fetch(:bash_helpers) do
          

            <<-EOT.gsub(/^ {14}/, '')
              # Source in all the helper functions
              source_helpers () {
                # Generate random integer in range [$1..$2]
                random_number () {
                  shuf -i ${1}-${2} -n 1
                }
                export -f random_number

                # Port strategies take (host, port) and return 0 if the port is in use,
                # 1 if it is free, and 127 if the strategy can't run here. All of them
                # read the local socket table, so the host argument is ignored.
                # Connect-based checks (nc, bash /dev/tcp, python) were removed because
                # they miss ports held by outgoing connections and can hang on a
                # saturated listener (ood_core#926).

                # Read the kernel's socket table directly. Present on any Linux host,
                # sees sockets from every user, in every state.
                port_used_proc(){
                  local hex f files=()
                  hex=$(printf ':%04X' "$2")
                  for f in /proc/net/tcp /proc/net/tcp6; do
                    [[ -r "$f" ]] && files+=("$f")
                  done
                  (( ${#files[@]} )) || return 127
                  awk -v p="$hex" 'FNR>1 && substr($2, length($2)-4) == p {found=1; exit} END{exit !found}' "${files[@]}"
                }

                # Same kernel table via iproute2. ss exits 0 whether or not anything
                # matched, so test for rows past the header instead of the exit status.
                port_used_ss(){
                  command -v ss >/dev/null 2>&1 || return 127
                  local out
                  out=$(ss -ant "sport = :$2" 2>/dev/null) || return 127
                  [[ $(printf '%s\\n' "$out" | wc -l) -gt 1 ]]
                }

                # Only sees the calling user's sockets.
                port_used_lsof(){
                  command -v lsof >/dev/null 2>&1 || return 127
                  lsof -i :"$2" >/dev/null 2>&1
                }

                # Check if port $1 is in use
                port_used () {
                  local port="${1#*:}"
                  local host=$((expr "${1}" : '\\(.*\\):' || echo "localhost") | awk 'END{print $NF}')
                  local port_strategies=(port_used_proc port_used_ss port_used_lsof)

                  for strategy in ${port_strategies[@]};
                  do
                    $strategy $host $port
                    status=$?
                    if [[ "$status" == "0" ]] || [[ "$status" == "1" ]]; then
                      return $status
                    fi
                  done

                  return 127
                }
                export -f port_used

                # Find available port in range [$2..$3] for host $1
                # Default host: localhost
                # Default port range: [#{min_port}..#{max_port}]
                # returns error code (0: success, 1: failed)
                # On success, the chosen port is echoed on stdout.
                find_port () {
                  local host="${1:-localhost}"
                  local min_port=${2:-#{min_port}}
                  local max_port=${3:-#{max_port}}
                  local port_range=($(shuf -i ${min_port}-${max_port}))
                  local retries=1 # number of retries over the port range if first attempt fails
                  for ((attempt=0; attempt<=$retries; attempt++)); do
                    for port in "${port_range[@]}"; do
                      if port_used "${host}:${port}"; then
                        continue
                      fi
                      echo "${port}"
                      return 0 # success
                    done
                  done

                  echo "error: failed to find available port in range ${min_port}..${max_port}" >&2
                  return 1 # failure
                }
                export -f find_port

                # Wait $2 seconds until port $1 is in use
                # Default: wait 30 seconds
                wait_until_port_used () {
                  local port="${1}"
                  local time="${2:-30}"
                  for ((i=1; i<=time*2; i++)); do
                    port_used "${port}"
                    port_status=$?
                    if [ "$port_status" == "0" ]; then
                      return 0
                    elif [ "$port_status" == "127" ]; then
                       echo "commands to find port were either not found or inaccessible."
                       echo "command options are /proc/net/tcp, ss, or lsof."
                       return 127
                    fi
                    sleep 0.5
                  done
                  return 1
                }
                export -f wait_until_port_used

                # Generate random alphanumeric password with $1 (default: #{password_size}) characters
                create_passwd () (
                  set +o pipefail # ensure pipefail disabled, `head` closing stdin causes SIGPIPE
                  tr -cd 'a-zA-Z0-9' < /dev/urandom 2> /dev/null | head -c${1:-#{password_size}}
                )
                export -f create_passwd
              }
              export -f source_helpers
            EOT
          end.to_s
        end

        # Shell code that is prepended at the top of the script body
        def header
          context.fetch(:header, "").to_s
        end

        # Shell code that is appended at the bottom of the script body
        def footer
          context.fetch(:footer, "").to_s
        end

        # Bash code that wraps around the body of the template script (use `%s`
        # to interpolate the body)
        def script_wrapper
          context.fetch(:script_wrapper, "%s").to_s % base_script
        end

        # Source in a developer defined script before running the main script
        def before_script
          context.fetch(:before_script) do
            before_file = context.fetch(:before_file, "before.sh").to_s

            "[[ -e \"#{before_file}\" ]] && source \"#{before_file}\""
          end.to_s
        end

        # Fork off a developer defined main script and possibly time it out after
        # a period of time
        def run_script
          context.fetch(:run_script) do
            timeout = context.fetch(:timeout, "").to_s

            timeout.empty? ? "\"#{script_file}\"" : "timeout #{timeout} \"#{script_file}\""
          end.to_s
        end

        # Path to the developer defined main script
        def script_file
          context.fetch(:script_file, "./script.sh").to_s
        end

        # Source in a developer defined script after running the main script
        def after_script
          context.fetch(:after_script) do
            after_file = context.fetch(:after_file, "after.sh").to_s

            "[[ -e \"#{after_file}\" ]] && source \"#{after_file}\""
          end.to_s
        end

        # Source in a developer defined clean up script that is run during the
        # clean up stage
        def clean_script
          context.fetch(:clean_script) do
            clean_file = context.fetch(:clean_file, "clean.sh").to_s

            "[[ -e \"#{clean_file}\" ]] && source \"#{clean_file}\""
          end.to_s
        end

        # The base script template
        def base_script
          <<-EOT.gsub(/^ {12}/, '')
            cd #{work_dir}

            # Export useful connection variables
            export host
            export port

            # Generate a connection yaml file with given parameters
            create_yml () {
              echo "Generating connection YAML file..."
              (
                umask 077
                echo -e "#{conn_params.map { |p| "#{p}: $#{p}" }.join('\n')}" > "#{conn_file}"
              )
            }

            # Cleanliness is next to Godliness
            clean_up () {
              echo "Cleaning up..."
              #{clean_script.gsub(/\n(?=[^\s])/, "\n  ")}
              [[ ${SCRIPT_PID} ]] && pkill -P ${SCRIPT_PID} || :
              pkill -P $$
              exit ${1:-0}
            }

            #{bash_helpers}
            source_helpers

            # Set host of current machine
            #{set_host}

            #{before_script}

            echo "Script starting..."
            chmod +x "#{script_file}"
            #{run_script} &
            SCRIPT_PID=$!

            #{after_script}

            # Create the connection yaml file
            create_yml

            # Wait for script process to finish
            wait ${SCRIPT_PID} || clean_up 1

            # Exit cleanly
            clean_up
          EOT
        end
    end
  end
end
