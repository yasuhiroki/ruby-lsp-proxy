# frozen_string_literal: true

require "json"
require_relative "item"

puts JSON.generate(Item.all.map(&:to_h))
puts JSON.generate(Item.find(1).to_h)
