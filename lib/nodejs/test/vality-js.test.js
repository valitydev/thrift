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

const test = require("tape");
const thrift = require("thrift");
const types = require("./gen-nodejs-vality/ValityJsTest_types");
const service = require("./gen-nodejs-vality/ValityJsService");

const shape = {
  values: { 7: [{ inner: { value: "kept" } }] },
  counters: { "9007199254740993": "exact", "-9007199254740993": "negative" },
  flags: new Map([
    [
      "outer",
      new Map([
        [true, "yes"],
        [false, "no"],
      ]),
    ],
  ]),
};

[thrift.TBinaryProtocol, thrift.TCompactProtocol].forEach(function (protocol) {
  test(
    "Vality maps round-trip through a callback RPC (" + protocol.name + ")",
    function (assert) {
      assert.timeoutAfter(5000);
      const payload = new types.Payload(shape);
      assert.ok(payload.values instanceof Map, "uses the native Map");
      assert.ok(payload.values.get(7)[0].get("inner") instanceof types.Map);

      const options = {
        protocol: protocol,
        transport: thrift.TBufferedTransport,
      };
      const server = thrift.createServer(
        service,
        {
          echo(value, label, done) {
            assert.equal(
              label,
              "caller argument",
              "IDL arguments named callback are forwarded",
            );
            done(null, value);
          },
        },
        options,
      );
      server.listen(0, "127.0.0.1", function () {
        const connection = thrift.createConnection(
          "127.0.0.1",
          server.address().port,
          options,
        );
        function finish(error, result) {
          connection.end();
          server.close();
          assert.error(error);
          if (result) {
            assert.equal(result.values.get(7)[0].get("inner").value, "kept");
            const counters = new Map(
              Array.from(result.counters, ([key, value]) => [
                thrift.toBigInt(key),
                value,
              ]),
            );
            assert.equal(counters.get(9007199254740993n), "exact");
            assert.equal(counters.get(-9007199254740993n), "negative");
            const flags = result.flags.get("outer");
            assert.equal(flags.get(true), "yes");
            assert.equal(flags.get(false), "no");
          }
          assert.end();
        }
        connection.once("error", finish);
        thrift
          .createClient(service, connection)
          .echo(payload, "caller argument", finish);
      });
    },
  );
});

test("ESM uses the selected runtime and handles an IDL type named Map", function (assert) {
  import("./gen-nodejs-vality-esm/ValityJsTest_types.mjs").then(
    function (esm) {
      const payload = new esm.Payload(shape);
      assert.ok(payload.values instanceof Map);
      assert.ok(payload.values.get(7)[0].get("inner") instanceof esm.Map);
      assert.equal(esm.BIG_KEYS.get(9007199254740993n), "large");
      assert.end();
    },
    function (error) {
      assert.error(error);
      assert.end();
    },
  );
});
