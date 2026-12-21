# frozen_string_literal: true

require "set"

# Port of test/test_rbac.py
RSpec.describe "RBAC models" do
  let(:actions) { Weaviate::Classes::RBAC::Actions }
  let(:permissions) { Weaviate::Classes::RBAC::Permissions }

  it "test_permissions_roles_only_manage_false" do
    expect(permissions.roles(read: false, role: "*").length).to eq(0)
  end

  it "test_permissions_roles_only_manage_true" do
    perms = permissions.roles(read: true, role: "*")
    expect(perms.length).to eq(1)
    expect(perms[0].actions.length).to eq(1)
  end

  it "test_permissions_roles" do
    perms = permissions.roles(read: true, create: false, role: "*")
    expect(perms.length).to eq(1)
    expect(perms[0].actions.length).to eq(1)
  end

  it "test_permissions_backup_read" do
    perms = permissions.backup(collection: "books", read: true)
    expect(perms.map(&:to_weaviate)).to eq(
      [[{ "action" => "read_backups", "backups" => { "collection" => "Books" } }]]
    )
  end

  it "test_role_parses_read_backups" do
    role = Weaviate::RBAC::Models::Role.from_weaviate_role(
      { "name" => "r", "permissions" => [{ "action" => "read_backups", "backups" => { "collection" => "Books" } }] }
    )
    expect(role.backups_permissions[0].actions).to eq(Set[actions::Backups::READ])
  end

  it "test_permissions_backup_roles_and_users_are_separate_permissions" do
    perms = permissions.backup(collection: %w[c1 c2], role: %w[r1 r2], user: %w[u1 u2], manage: true)
    expect(perms.map(&:to_weaviate)).to eq([
      [{ "action" => "manage_backups", "backups" => { "collection" => "C1" } }],
      [{ "action" => "manage_backups", "backups" => { "collection" => "C2" } }],
      [{ "action" => "manage_backups", "backups" => { "role" => "r1" } }],
      [{ "action" => "manage_backups", "backups" => { "role" => "r2" } }],
      [{ "action" => "manage_backups", "backups" => { "user" => "u1" } }],
      [{ "action" => "manage_backups", "backups" => { "user" => "u2" } }]
    ])
  end

  it "test_permissions_backup_without_target_sends_no_keys" do
    expect(permissions.backup(manage: true)).to be_empty
  end

  it "test_role_parses_backups_on_roles_and_users" do
    role = Weaviate::RBAC::Models::Role.from_weaviate_role(
      { "name" => "r", "permissions" => [
        { "action" => "manage_backups", "backups" => { "role" => "r1" } },
        { "action" => "manage_backups", "backups" => { "user" => "u1" } },
        { "action" => "manage_backups", "backups" => { "collection" => "*" } }
      ] }
    )
    expect(role.backups_permissions.map { |p| [p.collection, p.role, p.user] })
      .to eq([["", "r1", nil], ["", nil, "u1"], ["*", nil, nil]])
  end

  it "joins permissions on the same resource" do
    role = Weaviate::RBAC::Models::Role.from_weaviate_role(
      { "name" => "r", "permissions" => [
        { "action" => "read_data", "data" => { "collection" => "Books", "tenant" => "*" } },
        { "action" => "update_data", "data" => { "collection" => "Books", "tenant" => "*" } },
        { "action" => "read_data", "data" => { "collection" => "Other" } },
        { "action" => "read_roles", "roles" => { "role" => "x", "scope" => "match" } },
        { "action" => "some_new_action" }
      ] }
    )
    expect(role.data_permissions.length).to eq(2)
    expect(role.data_permissions[0].actions).to eq(Set["read_data", "update_data"])
    expect(role.data_permissions[1].tenant).to eq("*")
    expect(role.roles_permissions[0].scope).to eq(Weaviate::Classes::RBAC::RoleScope::MATCH)
    expect(role.permissions.length).to eq(3)
  end

  it "builds the remaining permission shapes" do
    expect(permissions.alias(alias: "a", collection: "c", create: true).first.to_weaviate)
      .to eq([{ "action" => "create_aliases", "aliases" => { "alias" => "A", "collection" => "c" } }])
    expect(permissions.data(collection: %w[a b], tenant: %w[t1 t2], read: true).length).to eq(4)
    expect(permissions::Nodes.minimal(read: true).first.to_weaviate)
      .to eq([{ "action" => "read_nodes", "nodes" => { "collection" => "*", "verbosity" => "minimal" } }])
    expect(permissions::Groups.oidc(group: "g", read: true).first.to_weaviate)
      .to eq([{ "action" => "read_groups", "groups" => { "group" => "g", "groupType" => "oidc" } }])
    expect(permissions.roles(role: "r", read: true, scope: "all").first.to_weaviate)
      .to eq([{ "action" => "read_roles", "roles" => { "role" => "r", "scope" => "all" } }])
    expect(permissions.cluster(read: false)).to eq([])
    expect(permissions.mcp(read: true).first.to_weaviate).to eq([{ "action" => "read_mcp" }])
  end
end

RSpec.describe Weaviate::RBAC::Roles do
  let(:permissions) { Weaviate::Classes::RBAC::Permissions }
  let(:backup_header) { "X-Weaviate-Accept-Backup-Principals" }
  let(:server_version) { "1.42.0" }
  let(:posts) { [] }
  let(:connection) do
    instance_double(Weaviate::Connect::Connection, weaviate_version: Weaviate::ServerVersion.from_string(server_version))
  end
  subject(:roles) { described_class.new(connection) }

  before do
    allow(connection).to receive(:post) do |_, weaviate_object:, headers: nil, **|
      posts << [weaviate_object, headers]
    end
  end

  def write_everywhere(perms)
    roles.create(role_name: "r", permissions: perms)
    roles.add_permissions(role_name: "r", permissions: perms)
    roles.remove_permissions(role_name: "r", permissions: perms)
  end

  context "with a server older than 1.42" do
    let(:server_version) { "1.41.5" }

    [{ role: "r1", manage: true }, { user: "u1", read: true }, { collection: "c1", role: "r1", manage: true }].each do |args|
      it "test_roles_executor_rejects_backup_principals_on_old_server[#{args.keys.join('-')}]" do
        perms = permissions.backup(**args)
        {
          create: { role_name: "r" }, add_permissions: { role_name: "r" },
          remove_permissions: { role_name: "r" }, has_permissions: { role: "r" }
        }.each do |method, kwargs|
          expect { roles.public_send(method, permissions: perms, **kwargs) }
            .to raise_error(Weaviate::Exceptions::WeaviateUnsupportedFeatureError, /1\.42\.0/)
        end
        expect(posts).to be_empty
      end
    end

    it "test_roles_executor_allows_collection_backup_permission_on_old_server" do
      roles.create(role_name: "r", permissions: permissions.backup(collection: "c1", manage: true))
      expect(posts).to eq([[
        { "name" => "r", "permissions" => [{ "action" => "manage_backups", "backups" => { "collection" => "C1" } }] },
        nil
      ]])
    end
  end

  it "test_roles_executor_sends_backup_principals_on_new_server" do
    roles.create(role_name: "r", permissions: permissions.backup(role: "r1", manage: true))
    roles.add_permissions(role_name: "r", permissions: permissions.backup(user: "u1", manage: true))
    expect(posts).to eq([
      [{ "name" => "r", "permissions" => [{ "action" => "manage_backups", "backups" => { "role" => "r1" } }] }, nil],
      [{ "permissions" => [{ "action" => "manage_backups", "backups" => { "user" => "u1" } }] }, nil]
    ])
  end

  {
    wildcard: [{ collection: "*", manage: true }],
    named_read: [{ collection: "c1", read: true }],
    several: [{ collection: %w[c1 c2], manage: true }],
    mixed_with_explicit: [{ collection: "c1", user: [], role: [], manage: true }, { collection: "c2", manage: true }]
  }.each do |name, args|
    it "test_backup_without_principals_requests_legacy_behaviour[#{name}]" do
      perms = args.map { |kwargs| permissions.backup(**kwargs) }
      _, warnings = Weaviate::Warnings.capture { write_everywhere(perms) }
      expect(warnings).to match_array([a_string_starting_with("Dep033:")] * 3)
      expect(posts.map(&:last)).to eq([{ backup_header => "false" }] * 3)
      resources = posts.flat_map { |payload, _| payload["permissions"].map { |perm| perm["backups"].keys } }
      expect(resources.uniq).to eq([["collection"]])
    end
  end

  [
    ["all-principals", "1.42.0", :backup, { collection: "*", user: "*", role: "*", manage: true }],
    ["no-principals", "1.42.0", :backup, { collection: "*", user: [], role: [], manage: true }],
    ["empty-user-only", "1.42.0", :backup, { collection: "*", user: [], manage: true }],
    ["role-only", "1.42.0", :backup, { collection: "*", role: "r1", manage: true }],
    ["no-collection", "1.42.0", :backup, { user: "u1", manage: true }],
    ["not-a-backup", "1.42.0", :collections, { collection: "*", read_config: true }],
    ["old-server", "1.41.5", :backup, { collection: "*", manage: true }],
    ["old-server-no-principals", "1.41.5", :backup, { collection: "*", user: [], role: [], manage: true }]
  ].each do |name, version, method, kwargs|
    context "with #{name}" do
      let(:server_version) { version }

      it "test_backup_permissions_keep_default_header[#{name}]" do
        _, warnings = Weaviate::Warnings.capture { write_everywhere(permissions.public_send(method, **kwargs)) }
        expect(warnings).to be_empty
        expect(posts.map(&:last)).to eq([nil] * 3)
      end
    end
  end

  it "test_backup_permission_read_from_role_keeps_default_header" do
    role = Weaviate::RBAC::Models::Role.from_weaviate_role(
      { "name" => "r", "permissions" => [{ "action" => "manage_backups", "backups" => { "collection" => "*" } }] }
    )
    _, warnings = Weaviate::Warnings.capture { write_everywhere(role.backups_permissions) }
    expect(warnings).to be_empty
    expect(posts.map(&:last)).to eq([nil] * 3)
  end
end
