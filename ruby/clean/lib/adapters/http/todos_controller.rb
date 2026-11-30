require "ipaddr"
require "json"
require "sinatra/base"
require "entities/todo"
require "use_cases/dto"
require "use_cases/list_todos"
require "use_cases/get_todo"
require "use_cases/create_todo"
require "use_cases/update_todo"
require "use_cases/delete_todo"
require "adapters/presenters/todo_presenter"

module Adapters
  module Http
    # Translates HTTP requests into use-case input DTOs and output DTOs into
    # HTTP responses. Knows nothing about how todos are stored.
    class TodosController < Sinatra::Base
      class BadRequest < StandardError; end

      Presenter = Presenters::TodoPresenter

      # Return JSON errors instead of Sinatra's HTML pages in every environment.
      set :show_exceptions, false
      set :raise_errors, false
      # Sinatra 4.1+ rejects requests whose Host header is not permitted. Allow
      # local hostnames explicitly so curl against localhost works in any RACK_ENV.
      set :host_authorization, { permitted_hosts: ["localhost", IPAddr.new("127.0.0.1"), IPAddr.new("::1")] }

      # Sinatra::Base.new forwards its arguments here; this is how use cases are injected.
      def initialize(app = nil, list:, get:, create:, update:, delete:)
        super(app)
        @list, @get, @create, @update, @delete = list, get, create, update, delete
      end

      before { content_type :json }

      get "/todos" do
        Presenter.many(@list.call)
      end

      get "/todos/:id" do
        Presenter.one(@get.call(UseCases::GetTodo::Input.new(id: todo_id)))
      end

      post "/todos" do
        body = json_body
        input = UseCases::CreateTodo::Input.new(
          title: field(body, "title", String),
          description: field(body, "description", String)
        )
        status 201
        Presenter.one(@create.call(input))
      end

      patch "/todos/:id" do
        id = todo_id
        body = json_body
        input = UseCases::UpdateTodo::Input.new(
          id: id,
          title: field(body, "title", String),
          description: field(body, "description", String),
          completed: field(body, "completed", TrueClass, FalseClass)
        )
        Presenter.one(@update.call(input))
      end

      delete "/todos/:id" do
        @delete.call(UseCases::DeleteTodo::Input.new(id: todo_id))
        halt 204
      end

      error BadRequest, Entities::ValidationError do
        status 400
        Presenter.error(env["sinatra.error"].message)
      end

      error UseCases::TodoNotFound do
        status 404
        Presenter.error(env["sinatra.error"].message)
      end

      not_found do
        Presenter.error("not found")
      end

      error StandardError do
        status 500
        Presenter.error("internal server error")
      end

      private

      def todo_id
        raise BadRequest, "id must be a positive integer" unless params[:id].match?(/\A[1-9]\d*\z/)

        Integer(params[:id], 10)
      end

      def json_body
        body = JSON.parse(request.body.read)
        raise BadRequest, "request body must be a JSON object" unless body.is_a?(Hash)

        body
      rescue JSON::ParserError
        raise BadRequest, "malformed JSON"
      end

      # Returns nil when the key is absent; rejects present values of the wrong type (including null).
      def field(body, key, *types)
        return nil unless body.key?(key)

        value = body[key]
        raise BadRequest, "#{key} has the wrong type" unless types.any? { value.is_a?(it) }

        value
      end
    end
  end
end
