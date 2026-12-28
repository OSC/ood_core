require "spec_helper"
require "ood_core/job/adapters/sge/qstat_xml_flavor"

describe QstatXmlFlavor do
  describe ".cluster_scheduler?" do
    def detect(schema)
      described_class.cluster_scheduler?('xmlns:xsd' => schema)
    end

    it "detects Open Cluster Scheduler and Gridware Cluster Scheduler" do
      expect(detect('https://github.com/hpc-gridware/clusterscheduler/raw/master/source/dist/util/resources/schemas/qstat/qstat.xsd')).to be true
      expect(detect('https://www.hpc-gridware.com/schemas/gridware-cluster-scheduler/qstat.xsd')).to be true
      expect(detect('https://example.org/Open_Cluster_Scheduler/qstat.xsd')).to be true
    end

    it "does not detect other Grid Engine flavors" do
      expect(detect('http://gridengine.sunsource.net/source/browse/*checkout*/gridengine/source/dist/util/resources/schemas/qstat/detailed_job_info.xsd?revision=1.11')).to be false
      expect(detect('http://arc.liv.ac.uk/repos/darcs/sge/source/dist/util/resources/schemas/qstat/qstat.xsd')).to be false
      expect(detect('https://example.org/clusterscheduler/qstat.xsd')).to be false
      expect(described_class.cluster_scheduler?({})).to be false
    end
  end
end
