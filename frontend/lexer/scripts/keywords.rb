#!/usr/bin/env ruby
# Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

module Keywords
  module_function

  def keywords
    @keywords
  end

  def active
    @active
  end

  def wrap_data(data)
    @keywords = data.keywords
    seen = {}
    @active = @keywords.select do |word|
      raise "Duplicate keyword #{word.name}" if seen.key?(word.name)
      seen[word.name] = true
      word.string = word.name
      roles = Array(word.keyword) + Array(word.keyword_like)
      raise "Invalid keyword category for #{word.name}" unless roles.empty? || roles == ['ets']
      !roles.empty?
    end
  end
end

def Gen.on_require(data)
  Keywords.wrap_data(data)
end

