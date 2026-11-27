# frozen_string_literal: true

require "json"
require "sinatra/base"
require_relative "item"

class App < Sinatra::Base
  before do
    content_type :json
  end

  get "/items" do
    JSON.generate(Item.all.map(&:to_h))
  end

  get "/items/:id" do
    item = Item.find(params[:id])
    halt 404, JSON.generate(error: "Not Found") unless item

    JSON.generate(item.to_h)
  end
end

App.run! if $PROGRAM_NAME == __FILE__
