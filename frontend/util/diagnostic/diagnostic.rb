#!/usr/bin/env ruby
# Copyright (c) 2025 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

require 'ostruct'
require 'set'
require 'delegate'

module Diagnostic
  module_function

  @diagnostics = []

  def diagnostics
    @diagnostics
  end

  def normalization_error
    warn "You probably need to run 'normalize_yaml', see ets_frontend/ets2panda/util/diagnostic/README.md"
    Kernel.exit 1
  end

  def configuration_error(msg)
    warn "Configuration Error: #{msg}"
    Kernel.exit 1
  end

  def verify_diagnostics_yamls(data)
    valid_kinds = Set[
      'warning', 'syntax', 'semantic', 'fatal',
      'arkts_config_error'
    ]
    allowed_fields = Set['name', 'id', 'message', 'code_fix_ids', 'suppression_name']

    diagnostic_types = data.each_pair.map { |k, _| k.to_s }.select { |k| valid_kinds.include?(k) }

    if diagnostic_types.size > 1
      configuration_error("Multiple diagnostic kinds in one file: #{diagnostic_types.join(', ')}")
    end

    data.each_pair do |key, _|
      key_str = key.to_s
      unless valid_kinds.include?(key_str) || key_str == 'graveyard'
        configuration_error("Unknown diagnostic kind '#{key_str}'")
      end
    end

    data.each_pair do |diagnostic_type, diagnostics|
      next unless valid_kinds.include?(diagnostic_type.to_s)

      diagnostics.each do |diagnostic|
        diagnostic.each_pair do |field, _|
          unless allowed_fields.include?(field.to_s)
            configuration_error("Unknown field '#{field}' in #{diagnostic_type} diagnostic '#{diagnostic.name}'")
          end
        end
      end
    end
  end

  def wrap_data(data)
    verify_diagnostics_yamls(data)

    graveyard = data.delete_field(:graveyard)
    data.freeze
    graveyard.each_cons(2) do |lhs, rhs|
      if lhs >= rhs
        warn "Graveyard is not strictly monotonically sorted, '#{lhs}' should come before '#{rhs}'"
        normalization_error
      end
    end
    graveyard = graveyard.to_set
    data.each_pair do |diagnostic_type, diagnostics|
      # Check if the YAML is in normal form according to ets_frontend/ets2panda/util/diagnostic/normalize_yaml
      diagnostics.map(&:name).each_cons(2) do |lhs, rhs|
        if lhs >= rhs
          warn "Message with name '#{lhs}' should come after '#{rhs}' for diagnostic type '#{diagnostic_type}'"
          normalization_error
        end
      end
      diagnostics.map(&:id).each do |id|
        if graveyard.member? id
          warn "'#{id}' used for diagnostic type #{diagnostic_type} is already in the graveyard, let it rest in peace"
          normalization_error
        end
      end
      diagnostics.map(&:id).group_by(&:itself).select { |_, v| v.size > 1 }.map(&:first).each do |duplicate|
        warn "Duplicate id '#{duplicate}' for diagnostic type '#{diagnostic_type}'"
        normalization_error
      end
      diagnostics.each do |diagnostic|
        if diagnostic.name.start_with?('LINT_') && !diagnostic.respond_to?(:suppression_name)
          configuration_error("Missing suppression name for '#{diagnostic.name}'")
        end
        if diagnostic.respond_to?(:suppression_name)
          name = diagnostic.suppression_name
          unless diagnostic_type.to_s == 'warning' && name.is_a?(String) && name.match?(/\A[a-z]+(?:-[a-z]+)*\z/)
            configuration_error("Invalid warning suppression name '#{name}' for '#{diagnostic.name}'")
          end
          if @diagnostics.any? { |existing| existing.suppression_name == name }
            configuration_error("Duplicate warning suppression name '#{name}'")
          end
        end
        diagnostic.type = diagnostic_type
        @diagnostics.append(diagnostic)
      end
    end
  end
end

def Gen.on_require(data)
  Diagnostic.wrap_data(data)
end
