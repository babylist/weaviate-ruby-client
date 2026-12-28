# frozen_string_literal: true

[
  Weaviate::Classes::Tenants::Tenant,
  Weaviate::Classes::Tenants::TenantCreate,
  Weaviate::Classes::Tenants::TenantUpdate
].each do |tenant_class|
  RSpec.describe tenant_class do
    it "test_activity_status_absent_from_constructor_signature" do
      expect(described_class.attribute_names).to include(:activity_status)
      expect(described_class.attribute_names).not_to include(:activityStatus)
    end

    %w[COLD FROZEN].each do |deprecated_status|
      it "test_activity_status_argument_is_deprecated[#{deprecated_status}]" do
        tenant, warnings = Weaviate::Warnings.capture do
          described_class.new(name: "tenant1", activityStatus: deprecated_status)
        end

        expect(warnings).to contain_exactly(/Dep034:.*activityStatus/)
        expect(tenant.activity_status).to eq("ACTIVE")
        expect(tenant.activityStatus).to eq("HOT")
        expect(tenant.model_dump).to eq({ "name" => "tenant1", "activityStatus" => "HOT" })
      end
    end

    it "test_activity_status_argument_works_without_deprecation_warning" do
      tenant, warnings = Weaviate::Warnings.capture do
        described_class.new(name: "tenant1", activity_status: "INACTIVE")
      end

      expect(warnings).to be_empty
      expect(tenant.activity_status).to eq("INACTIVE")
      expect(tenant.activityStatus).to eq("COLD")
    end

    it "test_model_dump_produces_same_server_payload" do
      expect(described_class.new(name: "tenant1").model_dump)
        .to eq({ "name" => "tenant1", "activityStatus" => "HOT" })
      expect(described_class.new(name: "tenant1", activity_status: "INACTIVE").model_dump)
        .to eq({ "name" => "tenant1", "activityStatus" => "COLD" })
    end

    it "prefers activity_status when both arguments are supplied" do
      tenant, warnings = Weaviate::Warnings.capture do
        described_class.new(name: "tenant1", activity_status: "INACTIVE", activityStatus: "HOT")
      end

      expect(warnings).to contain_exactly(/Dep034/)
      expect(tenant.activityStatus).to eq("COLD")
    end

    it "test_invalid_activity_status_argument_is_rejected" do
      expect { described_class.new(name: "tenant1", activityStatus: "INVALID") }
        .to raise_error(ArgumentError, /activityStatus.*activity_status/)
    end
  end
end
