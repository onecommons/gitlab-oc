# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'The public cloud page', feature_category: :groups_and_projects do
  it 'renders anonymously' do
    get '/cloud'

    expect(response).to have_gitlab_http_status(:ok)
    expect(response.body).to include('public-cloud-layout')
  end
end
