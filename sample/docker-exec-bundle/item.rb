# frozen_string_literal: true

class Item
  DATA = [
    { id: 1, name: "alpha" },
    { id: 2, name: "beta" }
  ].freeze

  attr_reader :id, :name

  def self.all
    DATA.map { |attrs| new(**attrs) }
  end

  def self.find(id)
    attrs = DATA.find { |item| item[:id] == Integer(id.to_s, 10) }
    attrs && new(**attrs)
  rescue ArgumentError
    nil
  end

  def initialize(id:, name:)
    @id = id
    @name = name
  end

  def to_h
    { id: id, name: name }
  end
end
