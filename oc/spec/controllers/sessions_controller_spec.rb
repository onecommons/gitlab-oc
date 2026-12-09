# frozen_string_literal: true

require 'spec_helper'

RSpec.describe SessionsController, feature_category: :system_access do
  include DeviseHelpers

  let(:user) { create(:user) }

  before do
    set_devise_mapping(context: request)
    sign_in(user)
  end

  def directives
    response.headers['Clear-Site-Data'].split(', ')
  end

  describe '#destroy' do
    it 'wipes the HTTP cache of a browser that was not remembered' do
      delete :destroy

      expect(directives).to contain_exactly('"cache"', '"storage"', '"executionContexts"', '"clientHints"')
    end

    it 'keeps the HTTP cache of a remembered browser, and still clears its storage' do
      cookies[:remember_user_token] = 'remembered'
      delete :destroy

      expect(directives).to contain_exactly('"storage"', '"executionContexts"', '"clientHints"')
      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
