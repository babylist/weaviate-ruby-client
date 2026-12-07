# frozen_string_literal: true

# Port of test/test_collection_selectors.py
RSpec.describe "collection selectors" do
  let(:connection) { instance_double(Weaviate::Connect::Connection) }

  def stub_post
    payloads = []
    allow(connection).to receive(:post) do |_path, weaviate_object:, **|
      payloads << weaviate_object
      Weaviate::Connect::HTTPResponse.new(
        200, JSON.generate({ "id" => "job", "status" => "STARTED", "path" => "/jobs/job", "backend" => "filesystem" })
      )
    end
    payloads
  end

  %w[backup restore export].product(%w[include exclude]).each do |operation, field|
    it "test_collection_selector_payload[#{field}-#{operation}]" do
      allow(connection).to receive(:weaviate_version).and_return(Weaviate::ServerVersion.new(1, 41, 0))
      payloads = stub_post
      selectors = ["ns1:Articles", "ns2:newsFeed", "bookReviews"]
      expected = ["ns1:Articles", "ns2:NewsFeed", "BookReviews"]
      # Backup and restore expand wildcard patterns; export matches exact collection names.
      if operation != "export"
        selectors.push("ns1:*", "*:news?", "*")
        expected.push("ns1:*", "*:News?", "*")
      end
      include = field == "include" ? selectors : nil
      exclude = field == "exclude" ? selectors : nil

      if operation == "export"
        Weaviate::Export::Export.new(connection).create(
          export_id: "job", backend: Weaviate::Export::ExportStorage::FILESYSTEM,
          file_format: Weaviate::Export::ExportFileFormat::PARQUET,
          include_collections: include, exclude_collections: exclude
        )
      else
        backup = Weaviate::Backup::Backup.new(connection)
        backup.public_send(operation == "backup" ? :create : :restore,
                           backup_id: "job", backend: Weaviate::Backup::BackupStorage::FILESYSTEM,
                           include_collections: include, exclude_collections: exclude)
      end

      expect(payloads.last[field]).to eq(expected)
    end
  end

  ["", ":Articles", "ns1:", "ns1:extra:articles"].each do |selector|
    it "test_malformed_exclusion_is_rejected_before_export[#{selector}]" do
      allow(connection).to receive(:weaviate_version).and_return(Weaviate::ServerVersion.new(1, 41, 0))
      expect(connection).not_to receive(:post)

      expect do
        Weaviate::Export::Export.new(connection).create(
          export_id: "job", backend: Weaviate::Export::ExportStorage::FILESYSTEM,
          file_format: Weaviate::Export::ExportFileFormat::PARQUET,
          exclude_collections: ["Articles", selector]
        )
      end.to raise_error(ArgumentError, /collection selector/)
    end
  end

  it "test_non_string_selector_is_rejected_before_backup" do
    expect(connection).not_to receive(:post)

    expect do
      Weaviate::Backup::Backup.new(connection).create(
        backup_id: "job", backend: Weaviate::Backup::BackupStorage::FILESYSTEM, include_collections: [42]
      )
    end.to raise_error(TypeError, /collection selector/)
  end
end
