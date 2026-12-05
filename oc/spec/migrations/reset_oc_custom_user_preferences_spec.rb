# frozen_string_literal: true

require 'spec_helper'

require_migration!

RSpec.describe ResetOCCustomUserPreferences, migration: :gitlab_main, feature_category: :user_profile do
  let(:organizations) { table(:organizations) }
  let(:users) { table(:users) }

  let(:organization) { organizations.create!(name: 'oc', path: 'oc') }

  def user(name, **attrs)
    users.create!(username: name, email: "#{name}@example.com", projects_limit: 10,
      organization_id: organization.id, **attrs)
  end

  it "maps the 15.11 fork's values to what they meant" do
    custom = user('custom', project_view: 3, dashboard: 10)
    activity = user('activity', dashboard: 11)

    migrate!

    expect(custom.reload).to have_attributes(project_view: 2, dashboard: 0)
    expect(activity.reload.dashboard).to eq(10)
  end

  it 'leaves other values alone' do
    readme = user('readme', project_view: 0, dashboard: 5)

    migrate!

    expect(readme.reload).to have_attributes(project_view: 0, dashboard: 5)
  end
end
