require 'rexml/document'
require 'rexml/streamlistener'
require 'time'
require 'ood_core/job/adapters/sge/qstat_xml_flavor'

# An XML stream listener to build an array of OodCore::Job::Info from qstat output
#
# Handles parsing `qstat -xml -r` which provides:
# :accounting_id
# :id
# :job_name
# :job_owner
# :procs
# :queue_name
# :status
# :wallclock_limit
class QstatXmlRListener
  # [Array<Hash>]
  attr_reader :parsed_jobs

  include REXML::StreamListener

  def initialize
    @parsed_jobs = []
    @current_job = {
      :tasks => [],
      :native => {
        :ST_name => ''
      } 
    }
    @current_text = nil
    @processing_JB_stdout_path_list = false

    @current_request = nil
    @cluster_scheduler = nil # unknown until the root element was read
    @native_tags = ['JB_job_number', 'JB_job_name', 'JB_version', 'JB_project', 'JB_exec_file', 'JB_script_file', 'JB_script_size', 'JB_submission_time', 'JB_execution_time', 'JB_deadline', 'JB_owner', 'JB_uid', 'JB_group', 'JB_gid', 'JB_account', 'JB_cwd', 'JB_notify', 'JB_type', 'JB_reserve', 'JB_priority', 'JB_jobshare', 'JB_verify', 'JB_checkpoint_attr', 'JB_checkpoint_interval', 'JB_restart']
  end

  def tag_start(name, attributes)
    @cluster_scheduler = QstatXmlFlavor.cluster_scheduler?(attributes) if @cluster_scheduler.nil?

    case name
    when 'hard_request'
      start_hard_request(attributes)
    when "JB_stdout_path_list"
      @processing_JB_stdout_path_list = true
    when 'queue_name'
      @current_text = '' # empty for pending jobs
    end
  end

  def tag_end(name)
    #Add text if in native_tags
    if (@native_tags.include?(name))
      @current_job[:native][:"#{name}"] = @current_text
    end
    
    case name
    when 'job_list'
      end_job_list
    when 'JB_job_number'
      end_JB_job_number
    when 'JB_name'
      end_JB_name
    when 'JB_owner'
      end_JB_owner
    when 'JB_project'
      end_JB_project
    when 'state'
      end_state
    when 'slots'
      end_slots
    when 'JB_submission_time', 'JAT_submission_time' # the latter in Open Cluster Scheduler
      end_JB_submission_time
    when 'queue_name'
      end_queue_name
    when 'hard_req_queue'
      end_hard_req_queue
    when 'JAT_start_time'
      end_JAT_start_time
    when 'hard_request'
      end_hard_request
    when 'tasks'
      add_child_tasks
    when 'PN_path'
      end_PN_path
    when 'ST_name'
      end_ST_name
    end
  end

  # Always store text nodes temporarily
  def text(text)
    @current_text = text
  end

  # Handle hard_request tags
  #
  # Multiple hard_request tags may be present and will be differentiated using their name attribute
  def start_hard_request(attributes)
    if attributes.key?('name')
      @current_request = attributes['name']
    else
      @current_request = nil
    end
  end

  # Attributes we need
  def end_JB_job_number
    @current_job[:id] = @current_text
  end

  def end_JB_owner
    @current_job[:job_owner] = @current_text
  end

  def end_JB_project
    @current_job[:accounting_id] = @current_text
  end

  def end_JB_name
    @current_job[:job_name] = @current_text
  end

  # Note that this is the native SGE type
  def end_state
    @current_job[:status] = @current_text
  end

  def end_slots
    @current_job[:procs] = @current_text.to_i
  end

  # The queue instance of a running job, e.g. all.q@node1
  def end_queue_name
    return unless @cluster_scheduler

    @current_job[:queue_name] = @current_text.split('@').first unless @current_text.empty?
  end

  def end_hard_req_queue
    @current_job[:queue_name] = @current_text
  end

  def end_JB_submission_time
    @current_job[:submission_time] = Time.parse(@current_text).to_i
  end

  def end_JAT_start_time
    @current_job[:dispatch_time] = Time.parse(@current_text).to_i
  end

  def end_hard_request
    return nil if @current_request.nil?

    case @current_request
    when 'h_rt'  # hard run time limit
      @current_job[:wallclock_limit] = @current_text.to_i
    end
  end

  def end_PN_path
    @current_job[:native][:PN_path] = @current_text if @processing_JB_stdout_path_list
    @processing_JB_stdout_path_list = false
  end

  def end_ST_name
    @current_job[:native][:ST_name] = @current_job[:native][:ST_name] + @current_text + ' '
  end

  # Store a completed job and reset current_job for the next pass
  def end_job_list
    @parsed_jobs << @current_job
    @current_job = {
      :tasks => [],
      :native => {}
    }
  end

  def add_child_tasks
    @current_job[:tasks] = OodCore::Job::ArrayIds.new(@current_text).ids.sort.map{
      |task_id| { :id => task_id, :status => :queued }
    }
  end
end
