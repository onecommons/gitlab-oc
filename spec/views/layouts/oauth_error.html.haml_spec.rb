# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'layouts/oauth_error', feature_category: :system_access do
  before do
    allow(view).to receive(:vite_enabled?).and_return(false)
    allow(Gitlab::Webpack::Manifest).to receive(:entrypoint_paths)
      .with('styles/errors', manifest_filename: anything)
      .and_return(%w[/assets/webpack/styles/errors.css])
    # OC Change: the fork's error pages need these too
    %w[application fonts tailwind].each do |name|
      allow(Gitlab::Webpack::Manifest).to receive(:entrypoint_paths)
        .with("styles/#{name}", manifest_filename: anything)
        .and_return(["/assets/webpack/styles/#{name}.css"])
    end
  end

  it 'links the Rspack error stylesheet' do
    render

    expect(rendered).to have_css('link[href="/assets/webpack/styles/errors.css"]', visible: :all)
  end
end
