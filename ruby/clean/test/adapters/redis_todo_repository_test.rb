require "test_helper"
require "securerandom"
require "adapters/repositories/redis_todo_repository"
require_relative "repository_contract"

# Runs against REDIS_URL (default redis://localhost:6380) under a random
# prefix, and skips when Redis is not reachable.
class RedisTodoRepositoryTest < Minitest::Test
  include RepositoryContract

  URL = ENV.fetch("REDIS_URL", "redis://localhost:6380")

  def setup
    @prefix = "todos:ruby:clean:test:#{SecureRandom.hex(4)}:"
    super
  rescue Redis::BaseConnectionError
    skip "Redis not reachable at #{URL}"
  end

  def teardown
    return unless @repository

    redis = Redis.new(url: URL)
    keys = redis.keys("#{@prefix}*")
    redis.del(*keys) unless keys.empty?
    redis.close
    @repository.close
  end

  def open_repository = Adapters::Repositories::RedisTodoRepository.new(url: URL, prefix: @prefix)
end
