# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Authn::OauthPairwiseApplication, feature_category: :system_access do
  let_it_be(:owner) { create(:user) }
  let_it_be(:group) { create(:group, owners: owner) }
  let_it_be(:user) { create(:user) }
  let_it_be_with_refind(:application) { create(:oauth_application, :oc_pairwise, owner: owner) }

  let(:pairwise) { application.oc_pairwise_application }

  def build_pairwise(**attributes)
    build(:oauth_application, :oc_pairwise, owner: owner, **attributes)
  end

  def sector_of(application)
    application.oc_pairwise_application.sector
  end

  describe 'the ID of a user' do
    it 'is stable, and differs between users and applications' do
      id = pairwise.subject_for(user)
      other = create(:oauth_application, :oc_pairwise, owner: owner)

      expect(id).to match(/\A[\w-]{43}\z/)
      expect(described_class.find(pairwise.id).subject_for(user)).to eq(id)
      expect(pairwise.subject_for(owner)).not_to eq(id)
      expect(other.oc_pairwise_application.subject_for(user)).not_to eq(id)
    end

    it 'survives a new client secret' do
      expect { application.tap(&:renew_secret).save! }
        .not_to change { application.reload.oc_pairwise_application.subject_for(user) }
    end

    it 'raises instead of falling back when the secret is missing' do
      pairwise.secret = nil

      expect { pairwise.subject_for(user) }.to raise_error(described_class::MissingSecretError)
    end

    it 'keeps the secret encrypted' do
      expect(pairwise.ciphertext_for(:secret).to_s).not_to include(pairwise.secret)
    end
  end

  describe 'sharing IDs' do
    it 'gives both applications the same ID, and lists each other' do
      other = create(:oauth_application, :oc_pairwise, owner: owner, oc_pairwise_ids_from: application.id.to_s)

      expect(other.oc_pairwise_application.subject_for(user)).to eq(pairwise.subject_for(user))
      expect(pairwise.applications_sharing_ids).to contain_exactly(other)
      expect(other.oc_pairwise_application.applications_sharing_ids).to contain_exactly(application)
    end

    it 'works for applications of a group and of the instance' do
      [{ owner: group, owner_type: 'Namespace' }, { owner: nil, owner_type: nil }].each do |attributes|
        first = create(:oauth_application, :oc_pairwise, **attributes)
        second = create(:oauth_application, :oc_pairwise, oc_pairwise_ids_from: first.id, **attributes)

        expect(sector_of(second)).to eq(sector_of(first))
      end
    end

    it 'refuses an application of another owner, or one that is not pairwise' do
      others = [
        create(:oauth_application, :oc_pairwise, owner: user),
        create(:oauth_application, :oc_pairwise, :group_owned, owner: group),
        create(:oauth_application, :oc_pairwise, :without_owner),
        create(:oauth_application, owner: owner)
      ]

      others.each do |other|
        joining = build_pairwise(oc_pairwise_ids_from: other.id)

        expect(joining).not_to be_valid
        expect(joining.errors[:base]).to include(/share user IDs with was not found/)
      end
    end
  end

  describe 'what a pairwise application may be' do
    it 'is off unless asked for' do
      expect(create(:oauth_application, owner: owner, oc_pairwise_ids: '0')).not_to be_oc_pairwise
      expect(create(:oauth_application, owner: owner)).not_to be_oc_pairwise
      expect(application).to be_oc_pairwise
    end

    where_cases = {
      'is not confidential' => { confidential: false },
      'has another scope' => { scopes: 'openid read_user' },
      'has only another scope' => { scopes: 'email' },
      'has no scopes, which would allow every scope' => { scopes: '' },
      'is trusted' => { trusted: true },
      'registered itself' => { dynamic: true },
      'uses the device grant' => { device_code_enabled: true },
      'does not use HTTPS' => { redirect_uri: 'http://provider.example.com/callback' },
      'uses a custom scheme' => { redirect_uri: 'provider://callback' },
      'has callbacks on two hosts' => { redirect_uri: "https://a.example.com/cb\nhttps://b.example.com/cb" },
      'has access rules' => { oc_access_policy_attributes: { 'auth_access' => 'normal' } }
    }

    where_cases.each do |description, attributes|
      it "is refused when it #{description}" do
        expect(build_pairwise(**attributes)).not_to be_valid
      end

      it "is refused when a later change means it #{description}" do
        expect(application.update(attributes)).to be(false)
      end
    end

    it 'is refused when it declares fine-grained permissions' do
      expect(build_pairwise.tap { |app| app.assign_attributes(attributes_for_granular) }).not_to be_valid
    end

    it 'can have several callbacks on its host, a new name and a token lifetime' do
      host = URI(application.redirect_uri).host

      expect(application.update(name: 'Renamed', redirect_uri: "https://#{host}/a\nhttps://#{host}/b",
        oc_access_policy_attributes: { 'access_token_ttl' => '600' })).to be(true)
    end

    it 'cannot move to another host or owner' do
      expect(application.update(redirect_uri: 'https://elsewhere.example.com/callback')).to be(false)
      expect(application.reload.update(owner: user)).to be(false)
    end

    it 'cannot be switched on or off later' do
      ordinary = create(:oauth_application, owner: owner)

      expect(application.update(oc_pairwise_ids: '0')).to be(false)
      expect(ordinary.update(oc_pairwise_ids: '1')).to be(false)
      expect(application.reload).to be_oc_pairwise
      expect(ordinary.reload).not_to be_oc_pairwise
    end
  end

  it 'keeps its applications off the IAM service, whose tokens hold the real user ID' do
    stub_feature_flags(proxy_oauth_requests_to_iam_service: true)

    expect(create(:oauth_application, owner: owner).iam_routing_enabled?).to be(true)
    expect(application.iam_routing_enabled?).to be(false)
  end

  context 'when the flag is off' do
    before do
      stub_feature_flags(oc_pairwise_oauth_applications: false)
    end

    it 'cannot be created, but still works', :aggregate_failures do
      expect(build_pairwise).not_to be_valid
      expect(application.update(name: 'Renamed')).to be(true)
      expect(application).to be_oc_pairwise
    end
  end

  describe 'a rollback of its migrations' do
    it 'is refused while there are any', :aggregate_failures do
      application

      %w[20261227213718_create_oc_oauth_pairwise_applications
        20261227235900_add_sector_applications_count_to_oc_oauth_pairwise_applications].each do |file|
        require Rails.root.join('db/migrate', file)
        migration = file.sub(/\A\d+_/, '').camelize.constantize.new

        expect { migration.down }.to raise_error(/Delete the OAuth applications/)
      end
      expect(described_class.count).to be > 0
    end
  end

  it 'is deleted with its application' do
    expect { application.destroy! }.to change { described_class.count }.by(-1)
  end

  def attributes_for_granular
    granular = build(:oauth_application, :granular, owner: owner)

    { oauth_application_granular_scopes: granular.oauth_application_granular_scopes }
  end
end
