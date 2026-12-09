# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Blueprint discovery', feature_category: :groups_and_projects do
  it 'mounts the app and declares its canonical URL' do
    get '/explore/blueprints'

    expect(response).to have_gitlab_http_status(:ok)
    expect(response.body).to include('js-oc-explore-blueprints')
    expect(response.headers['Link']).to eq(%(<#{Gitlab.config.gitlab.url}/explore/blueprints>; rel="canonical"))
  end

  it 'serves each tab from the same action, so a reload keeps the tab' do
    %w[verified starred all].each do |tab|
      get "/explore/blueprints/#{tab}"

      expect(response).to have_gitlab_http_status(:ok)
      expect(response.body).to include('js-oc-explore-blueprints')
    end
  end

  describe 'the cached first page', :use_clean_rails_memory_store_caching do
    def embedded?
      response.body.include?('data-initial-data="{&quot;cached&quot;:true}"')
    end

    before do
      Rails.cache.write(OC::Projects::ExploreBlueprintsCache::CACHE_KEY, '{"cached":true}')
    end

    it 'is embedded for anonymous visitors' do
      get '/explore/blueprints'

      expect(embedded?).to be(true)
    end

    it 'is left out when the URL asks for another page or order' do
      get '/explore/blueprints?sort=stars_desc'

      expect(embedded?).to be(false)
    end

    # They may see blueprints the cached page leaves out.
    it 'is left out for signed-in users' do
      sign_in(create(:user))
      get '/explore/blueprints'

      expect(embedded?).to be(false)
    end

    it 'is left out until the cache is filled' do
      Rails.cache.clear
      get '/explore/blueprints'

      expect(response.body).not_to include('data-initial-data')
    end
  end

  it 'heads the page with the fork name, not GitLab Explore' do
    get '/explore/blueprints'

    expect(response.body).to include('Explore Unfurl Cloud')
  end

  it 'shows the welcome banner until it is dismissed' do
    get '/explore/blueprints'
    expect(response.body).to include('js-uf-welcome-banner')

    get '/explore/blueprints', headers: { 'Cookie' => 'uf_welcome_banner_dismissed=true' }
    expect(response.body).not_to include('js-uf-welcome-banner')
  end

  it 'leads Explore with blueprints' do
    get '/explore'

    expect(response).to redirect_to('/explore/blueprints')
  end
end
