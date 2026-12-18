# Recognizes the Grid Engine flavor from the output of qstat -xml.
#
# Open Cluster Scheduler and Gridware Cluster Scheduler name their XML schema
# in the root element, for example:
#   xmlns:xsd="https://github.com/hpc-gridware/clusterscheduler/raw/master/..."
module QstatXmlFlavor
  CLUSTER_SCHEDULER = /cluster[-_ ]?scheduler/i
  CLUSTER_SCHEDULER_VENDOR = /gridware|open/i

  # @param root_attributes [Hash] the attributes of the root element
  # @return [Boolean] whether Open or Gridware Cluster Scheduler wrote the XML
  def self.cluster_scheduler?(root_attributes)
    root_attributes.each_value.any? do |value|
      value.match?(CLUSTER_SCHEDULER) && value.match?(CLUSTER_SCHEDULER_VENDOR)
    end
  end
end
