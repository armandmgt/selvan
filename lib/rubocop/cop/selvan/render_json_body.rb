# frozen_string_literal: true

module RuboCop
  module Cop
    module Selvan
      # Native JSON bodies are Jbuilder views (docs/native-json-api.md): the
      # action picks the format, and `<action>.json.jbuilder` lists the fields.
      # Errors go through `render_json_error` / `render_json_validation_failed`.
      #
      # @example
      #   # bad
      #   format.json { render json: { id: @activity.id, name: @activity.name } }
      #
      #   # good: renders app/views/activities/update.json.jbuilder
      #   format.json
      class RenderJsonBody < Base
        MSG = "Render a JSON body from a Jbuilder view (`<action>.json.jbuilder`); errors go through " \
              "`render_json_error`. See docs/native-json-api.md."

        RESTRICT_ON_SEND = %i[render].freeze

        # @!method render_json?(node)
        def_node_matcher :render_json?, <<~PATTERN
          (send nil? :render (hash <(pair (sym :json) _) ...>))
        PATTERN

        def on_send(node)
          add_offense(node) if render_json?(node)
        end
      end
    end
  end
end
