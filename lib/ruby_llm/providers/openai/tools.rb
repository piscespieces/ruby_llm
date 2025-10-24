# frozen_string_literal: true

module RubyLLM
  module Providers
    class OpenAI
      # Tools methods of the OpenAI API integration
      module Tools
        module_function

        def tool_for(tool)
          definition = {
            type: 'function',
            function: {
              name: tool.name,
              description: tool.description,
              parameters: {
                type: 'object',
                properties: tool.parameters.transform_values { |param| param_schema(param) },
                required: tool.parameters.select { |_, p| p.required }.keys
              }
            }
          }
          return definition unless tool.respond_to?(:provider_params)
          return definition if tool.provider_params.empty?

          RubyLLM::Utils.deep_merge(definition, tool.provider_params)
        end

        def param_schema(param)
          # --- handle union types (anyOf/oneOf) ---
          if param.type == :union && param.properties.is_a?(Array)
            types = param.properties.map { |p| p.type.to_s }.uniq
            schema = { type: types }
            schema[:description] = param.description if param.description

            # if this is an anyOf [array, null]
            array_branch = param.properties.find { |p| p.type.to_s == "array" }
            if array_branch
              items = array_branch.instance_variable_get(:@items)
              schema[:items] = items || { type: "object" }
              return schema
            end

            # if this is an anyOf [object, null]
            object_branch = param.properties.find { |p| p.type.to_s == "object" }
            if object_branch
              schema[:properties] = object_branch.properties.transform_values { |subp| param_schema(subp) }
              return schema
            end

            return schema
          end

          # --- handle normal (non-union) params ---
          schema = {
            type: param.type.to_s,
            description: param.description
          }.compact

          # handle arrays
          if param.type.to_s == "array"
            items = param.instance_variable_get(:@items)
            schema[:items] =
              if items
                items
              elsif param.default.is_a?(Array) && param.default.all? { |v| v.is_a?(String) }
                { type: "string", enum: param.default }
              else
                { type: "object" }
              end
          end

          # handle objects with nested properties
          if param.type.to_s == "object" && param.properties.is_a?(Hash)
            schema[:properties] = param.properties.transform_values { |p| param_schema(p) }
          end

          schema
        end

        def format_tool_calls(tool_calls)
          return nil unless tool_calls&.any?

          tool_calls.map do |_, tc|
            {
              id: tc.id,
              type: 'function',
              function: {
                name: tc.name,
                arguments: JSON.generate(tc.arguments)
              }
            }
          end
        end

        def parse_tool_call_arguments(tool_call)
          arguments = tool_call.dig('function', 'arguments')

          if arguments.nil? || arguments.empty?
            {}
          else
            JSON.parse(arguments)
          end
        end

        def parse_tool_calls(tool_calls, parse_arguments: true)
          return nil unless tool_calls&.any?

          tool_calls.to_h do |tc|
            [
              tc['id'],
              ToolCall.new(
                id: tc['id'],
                name: tc.dig('function', 'name'),
                arguments: if parse_arguments
                             parse_tool_call_arguments(tc)
                           else
                             tc.dig('function', 'arguments')
                           end
              )
            ]
          end
        end
      end
    end
  end
end
