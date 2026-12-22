#
# Licensed to the Apache Software Foundation (ASF) under one
# or more contributor license agreements. See the NOTICE file
# distributed with this work for additional information
# regarding copyright ownership. The ASF licenses this file
# to you under the Apache License, Version 2.0 (the
# "License"); you may not use this file except in compliance
# with the License. You may obtain a copy of the License at
#
#   http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing,
# software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
# KIND, either express or implied. See the License for the
# specific language governing permissions and limitations
# under the License.
#

THRIFT = $(top_builddir)/compiler/cpp/thrift

# Keep the cross-test schema compatible with other implementations without UUID support.
THRIFT_FILES = ../v0.16/ThriftTest.thrift

ERL_FLAG = erlang

.generated: $(THRIFT) $(THRIFT_FILES)
	$(THRIFT) --gen $(ERL_FLAG) -o src $(THRIFT_FILES)
	touch .generated

precross: .generated
	$(REBAR) compile

clean:
	rm -f .generated
	rm -rf src/gen-erlang
	$(REBAR) clean

dist-hook:
	$(RM) -r $(distdir)/.generated $(distdir)/_build/ $(distdir)/src/gen-erlang/
