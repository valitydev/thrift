/*
 * Licensed to the Apache Software Foundation (ASF) under one
 * or more contributor license agreements. See the NOTICE file
 * distributed with this work for additional information
 * regarding copyright ownership. The ASF licenses this file
 * to you under the Apache License, Version 2.0 (the
 * "License"); you may not use this file except in compliance
 * with the License. You may obtain a copy of the License at
 *
 *   http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing,
 * software distributed under the License is distributed on an
 * "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
 * KIND, either express or implied. See the License for the
 * specific language governing permissions and limitations
 * under the License.
 */

struct Map {
  1: string value
}

struct Payload {
  1: map<i32, list<map<string, Map>>> values
  2: map<i64, string> counters
  3: map<string, map<bool, string>> flags
}

const map<i64, string> BIG_KEYS = {9007199254740993: "large"}

service ValityJsService {
  Payload echo(1: Payload callback, 2: string _callback)
}
