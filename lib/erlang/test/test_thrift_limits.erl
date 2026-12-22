%%
%% Licensed to the Apache Software Foundation (ASF) under one
%% or more contributor license agreements. See the NOTICE file
%% distributed with this work for additional information
%% regarding copyright ownership. The ASF licenses this file
%% to you under the Apache License, Version 2.0 (the
%% "License"); you may not use this file except in compliance
%% with the License. You may obtain a copy of the License at
%%
%%   http://www.apache.org/licenses/LICENSE-2.0
%%
%% Unless required by applicable law or agreed to in writing,
%% software distributed under the License is distributed on an
%% "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
%% KIND, either express or implied. See the License for the
%% specific language governing permissions and limitations
%% under the License.
%%

-module(test_thrift_limits).
-include_lib("eunit/include/eunit.hrl").
-include("thrift_constants.hrl").
-include("thrift_protocol.hrl").

-export([struct_info/1, record_name/1]).

struct_info('Node') ->
    {struct, struct, [
        {1, optional, {struct, struct, {?MODULE, 'Node'}}, 'field1', undefined},
        {2, optional, i32, 'field2', undefined}
    ]};
struct_info('ListNode') ->
    {struct, struct, [
        {1, optional, {list, {struct, struct, {?MODULE, 'ListNode'}}}, 'field1', undefined}
    ]}.

record_name('Node') -> 'Node';
record_name('ListNode') -> 'ListNode'.

-define(COMPACT_STRUCT_FIELD, 16#1C).
-define(COMPACT_VARINT_ERROR, {error, {invalid_data, "Variable-length int exceeds 10 bytes"}}).

binary_protocol(Bytes) ->
    binary_protocol(Bytes, []).

binary_protocol(Bytes, Options) ->
    {ok, Transport} = thrift_membuffer_transport:new(Bytes),
    {ok, Proto} = thrift_binary_protocol:new(Transport, Options),
    Proto.

compact_protocol(Bytes) ->
    compact_protocol(Bytes, []).

compact_protocol(Bytes, Options) ->
    {ok, Transport} = thrift_membuffer_transport:new(Bytes),
    {ok, Proto} = thrift_compact_protocol:new(Transport, Options),
    Proto.

encode(ProtocolModule, Fragments) ->
    {ok, Transport} = thrift_membuffer_transport:new(),
    {ok, Proto0} = ProtocolModule:new(Transport),
    Proto1 = lists:foldl(
        fun(Fragment, Proto) ->
            {NextProto, ok} = thrift_protocol:write(Proto, Fragment),
            NextProto
        end,
        Proto0,
        Fragments),
    {_Proto2, {ok, Bin}} = thrift_protocol:close_transport(Proto1),
    Bin.

with_env(Key, Value, Fun) ->
    Old = application:get_env(thrift, Key),
    application:set_env(thrift, Key, Value),
    try
        Fun()
    after
        case Old of
            undefined -> application:unset_env(thrift, Key);
            {ok, OldValue} -> application:set_env(thrift, Key, OldValue)
        end
    end.

message_begin(Name) ->
    #protocol_message_begin{name = Name, type = 1, seqid = 1}.

%% Binary protocol: negative sizes.

binary_negative_string_size_test() ->
    Proto = binary_protocol(<<(-1):32/signed-big>>),
    ?assertError(
        {protocol_error, negative_size},
        thrift_protocol:read(Proto, string)).

binary_negative_map_size_test() ->
    Proto = binary_protocol(
        <<?tType_STRING:8, ?tType_STRING:8, (-1):32/signed-big>>),
    ?assertError(
        {protocol_error, negative_size},
        thrift_protocol:read(Proto, map_begin)).

binary_negative_list_size_test() ->
    Proto = binary_protocol(
        <<?tType_I32:8, (-1):32/signed-big>>),
    ?assertError(
        {protocol_error, negative_size},
        thrift_protocol:read(Proto, list_begin)).

binary_negative_set_size_test() ->
    Proto = binary_protocol(
        <<?tType_I32:8, (-1):32/signed-big>>),
    ?assertError(
        {protocol_error, negative_size},
        thrift_protocol:read(Proto, set_begin)).

binary_negative_message_name_size_test() ->
    Proto = binary_protocol(<<16#80010001:32/unsigned-big, (-1):32/signed-big>>),
    ?assertError(
        {protocol_error, negative_size},
        thrift_protocol:read(Proto, message_begin)).

%% Compact protocol: varint length.

compact_varint_too_long_test() ->
    Bytes = <<(binary:copy(<<16#80>>, 10))/binary, 0>>,
    Proto = compact_protocol(Bytes),
    {_Proto1, Result} = thrift_protocol:read(Proto, i32),
    ?assertEqual(?COMPACT_VARINT_ERROR, Result).

compact_varint_exactly_ten_bytes_test() ->
    Bytes = <<(binary:copy(<<16#80>>, 9))/binary, 0>>,
    Proto = compact_protocol(Bytes),
    {_Proto1, Result} = thrift_protocol:read(Proto, i64),
    ?assertEqual({ok, 0}, Result).

compact_invalid_protocol_id_test() ->
    Proto = compact_protocol(<<0:8>>),
    {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
    ?assertEqual({error, {bad_compact_protocol_id, 0}}, Result).

%% Message size limit.

binary_message_size_limit_test() ->
    Bin = encode(thrift_binary_protocol, [message_begin("name")]),
    Proto = binary_protocol(Bin, [{max_message_size, 8}]),
    {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
    ?assertEqual({error, {message_size_exceeds_maximum, 8}}, Result).

binary_message_size_exact_test() ->
    Bin = encode(thrift_binary_protocol, [message_begin("name")]),
    Size = byte_size(Bin),
    Proto = binary_protocol(Bin, [{max_message_size, Size}]),
    {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
    ?assertMatch(#protocol_message_begin{}, Result),
    ProtoTooSmall = binary_protocol(Bin, [{max_message_size, Size - 1}]),
    {_Proto2, Error} = thrift_protocol:read(ProtoTooSmall, message_begin),
    ?assertEqual({error, {message_size_exceeds_maximum, Size - 1}}, Error).

binary_message_budget_resets_test() ->
    Bin = encode(thrift_binary_protocol, [message_begin("name")]),
    Size = byte_size(Bin),
    Proto = binary_protocol(<<Bin/binary, Bin/binary>>, [{max_message_size, Size}]),
    {Proto1, #protocol_message_begin{}} = thrift_protocol:read(Proto, message_begin),
    {Proto2, #protocol_message_begin{}} = thrift_protocol:read(Proto1, message_begin),
    {_Proto3, ok} = thrift_protocol:read(Proto2, message_end).

binary_message_body_size_limit_test() ->
    Bin = encode(thrift_binary_protocol, [
        message_begin("name"),
        {string, binary:copy(<<"a">>, 10)}
    ]),
    Proto = binary_protocol(Bin, [{max_message_size, 20}]),
    {Proto1, #protocol_message_begin{}} = thrift_protocol:read(Proto, message_begin),
    {_Proto2, Result} = thrift_protocol:read(Proto1, string),
    ?assertEqual({error, {message_size_exceeds_maximum, 20}}, Result).

binary_message_size_limit_from_app_env_test() ->
    with_env(max_message_size, 8, fun() ->
        Bin = encode(thrift_binary_protocol, [message_begin("name")]),
        Proto = binary_protocol(Bin),
        {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
        ?assertEqual({error, {message_size_exceeds_maximum, 8}}, Result)
    end).

binary_message_size_limit_from_factory_test() ->
    Bin = encode(thrift_binary_protocol, [message_begin("name")]),
    TransportFactory = fun() -> thrift_membuffer_transport:new(Bin) end,
    {ok, ProtocolFactory} = thrift_binary_protocol:new_protocol_factory(
        TransportFactory, [{max_message_size, 8}]),
    {ok, Proto} = ProtocolFactory(),
    {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
    ?assertEqual({error, {message_size_exceeds_maximum, 8}}, Result).

compact_message_size_limit_test() ->
    Bin = encode(thrift_compact_protocol, [message_begin("name")]),
    Proto = compact_protocol(Bin, [{max_message_size, 4}]),
    {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
    ?assertEqual({error, {message_size_exceeds_maximum, 4}}, Result).

compact_message_size_exact_test() ->
    Bin = encode(thrift_compact_protocol, [message_begin("name")]),
    Size = byte_size(Bin),
    Proto = compact_protocol(Bin, [{max_message_size, Size}]),
    {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
    ?assertMatch(#protocol_message_begin{}, Result),
    ProtoTooSmall = compact_protocol(Bin, [{max_message_size, Size - 1}]),
    {_Proto2, Error} = thrift_protocol:read(ProtoTooSmall, message_begin),
    ?assertEqual({error, {message_size_exceeds_maximum, Size - 1}}, Error).

compact_message_budget_resets_test() ->
    Bin = encode(thrift_compact_protocol, [message_begin("name")]),
    Size = byte_size(Bin),
    Proto = compact_protocol(<<Bin/binary, Bin/binary>>, [{max_message_size, Size}]),
    {Proto1, #protocol_message_begin{}} = thrift_protocol:read(Proto, message_begin),
    {Proto2, #protocol_message_begin{}} = thrift_protocol:read(Proto1, message_begin),
    {_Proto3, ok} = thrift_protocol:read(Proto2, message_end).

compact_message_body_size_limit_test() ->
    Bin = encode(thrift_compact_protocol, [
        message_begin("name"),
        {string, binary:copy(<<"a">>, 10)}
    ]),
    Proto = compact_protocol(Bin, [{max_message_size, 12}]),
    {Proto1, #protocol_message_begin{}} = thrift_protocol:read(Proto, message_begin),
    {_Proto2, Result} = thrift_protocol:read(Proto1, string),
    ?assertEqual({error, {message_size_exceeds_maximum, 12}}, Result).

compact_message_size_limit_from_app_env_test() ->
    with_env(max_message_size, 4, fun() ->
        Bin = encode(thrift_compact_protocol, [message_begin("name")]),
        Proto = compact_protocol(Bin),
        {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
        ?assertEqual({error, {message_size_exceeds_maximum, 4}}, Result)
    end).

compact_message_size_limit_from_factory_test() ->
    Bin = encode(thrift_compact_protocol, [message_begin("name")]),
    TransportFactory = fun() -> thrift_membuffer_transport:new(Bin) end,
    {ok, ProtocolFactory} = thrift_compact_protocol:new_protocol_factory(
        TransportFactory, [{max_message_size, 4}]),
    {ok, Proto} = ProtocolFactory(),
    {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
    ?assertEqual({error, {message_size_exceeds_maximum, 4}}, Result).

%% Message name limit.

binary_message_name_limit_test() ->
    Name = binary:copy(<<"a">>, ?MAX_MESSAGE_NAME_SIZE + 1),
    Bin = encode(thrift_binary_protocol, [message_begin(Name)]),
    Proto = binary_protocol(Bin),
    {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
    ?assertEqual(
        {error, {message_name_exceeds_maximum, ?MAX_MESSAGE_NAME_SIZE}},
        Result).

binary_message_name_at_limit_test() ->
    Name = binary:copy(<<"a">>, ?MAX_MESSAGE_NAME_SIZE),
    Bin = encode(thrift_binary_protocol, [message_begin(Name)]),
    Proto = binary_protocol(Bin),
    {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
    ?assertMatch(#protocol_message_begin{}, Result),
    ?assertEqual(binary_to_list(Name), Result#protocol_message_begin.name).

compact_message_name_limit_test() ->
    Name = binary:copy(<<"a">>, ?MAX_MESSAGE_NAME_SIZE + 1),
    Bin = encode(thrift_compact_protocol, [message_begin(Name)]),
    Proto = compact_protocol(Bin),
    {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
    ?assertEqual(
        {error, {message_name_exceeds_maximum, ?MAX_MESSAGE_NAME_SIZE}},
        Result).

compact_message_name_at_limit_test() ->
    Name = binary:copy(<<"a">>, ?MAX_MESSAGE_NAME_SIZE),
    Bin = encode(thrift_compact_protocol, [message_begin(Name)]),
    Proto = compact_protocol(Bin),
    {_Proto1, Result} = thrift_protocol:read(Proto, message_begin),
    ?assertMatch(#protocol_message_begin{}, Result),
    ?assertEqual(binary_to_list(Name), Result#protocol_message_begin.name).

%% Skip recursion depth limit.

binary_skip_depth_limit_test() ->
    Depth = ?DEFAULT_RECURSION_DEPTH + 5,
    Bytes = <<(binary:copy(<<?tType_STRUCT:8, 1:16/signed-big>>, Depth))/binary,
        (binary:copy(<<?tType_STOP:8>>, Depth + 1))/binary>>,
    Proto = binary_protocol(Bytes),
    ?assertError(
        {protocol_error, max_skip_depth_exceeded},
        thrift_protocol:skip(Proto, struct)).

binary_skip_shallow_test() ->
    Depth = 5,
    Bytes = <<(binary:copy(<<?tType_STRUCT:8, 1:16/signed-big>>, Depth))/binary,
        (binary:copy(<<?tType_STOP:8>>, Depth + 1))/binary>>,
    Proto = binary_protocol(Bytes),
    {_Proto1, Result} = thrift_protocol:skip(Proto, struct),
    ?assertEqual(ok, Result).

compact_skip_depth_limit_test() ->
    Depth = ?DEFAULT_RECURSION_DEPTH + 5,
    Bytes = <<(binary:copy(<<?COMPACT_STRUCT_FIELD:8>>, Depth))/binary,
        (binary:copy(<<0:8>>, Depth + 1))/binary>>,
    Proto = compact_protocol(Bytes),
    ?assertError(
        {protocol_error, max_skip_depth_exceeded},
        thrift_protocol:skip(Proto, struct)).

compact_skip_shallow_test() ->
    Depth = 5,
    Bytes = <<(binary:copy(<<?COMPACT_STRUCT_FIELD:8>>, Depth))/binary,
        (binary:copy(<<0:8>>, Depth + 1))/binary>>,
    Proto = compact_protocol(Bytes),
    {_Proto1, Result} = thrift_protocol:skip(Proto, struct),
    ?assertEqual(ok, Result).

skip_explicit_depth_limit_test() ->
    Bytes = <<(binary:copy(<<?tType_STRUCT:8, 1:16/signed-big>>, 5))/binary,
        (binary:copy(<<?tType_STOP:8>>, 6))/binary>>,
    Proto = binary_protocol(Bytes),
    ?assertError(
        {protocol_error, max_skip_depth_exceeded},
        thrift_protocol:skip(Proto, struct, 4)),
    Proto2 = binary_protocol(Bytes),
    ?assertMatch({_, ok}, thrift_protocol:skip(Proto2, struct, 32)).

%% Read recursion depth limit.

node_chain(1) ->
    <<?tType_STOP:8>>;
node_chain(N) ->
    Inner = node_chain(N - 1),
    <<?tType_STRUCT:8, 1:16/signed-big, Inner/binary, ?tType_STOP:8>>.

listnode_chain(1) ->
    <<?tType_STOP:8>>;
listnode_chain(N) ->
    Inner = listnode_chain(N - 1),
    <<?tType_LIST:8, 1:16/signed-big, ?tType_STRUCT:8, 1:32/signed-big,
        Inner/binary, ?tType_STOP:8>>.

compact_node_chain(1) ->
    <<0:8>>;
compact_node_chain(N) when N > 1 ->
    Inner = compact_node_chain(N - 1),
    <<?COMPACT_STRUCT_FIELD:8, Inner/binary, 0:8>>.

read_depth_limit_test() ->
    AtLimit = binary_protocol(node_chain(?DEFAULT_RECURSION_DEPTH)),
    ?assertMatch(
        {_, {ok, _}},
        thrift_protocol:read(AtLimit, {struct, struct, {?MODULE, 'Node'}})),
    PastLimit = binary_protocol(node_chain(?DEFAULT_RECURSION_DEPTH + 1)),
    ?assertError(
        {protocol_error, max_skip_depth_exceeded},
        thrift_protocol:read(PastLimit, {struct, struct, {?MODULE, 'Node'}})).

read_and_skip_agree_at_limit_test() ->
    AtLimit = node_chain(?DEFAULT_RECURSION_DEPTH),
    ?assertMatch(
        {_, {ok, _}},
        thrift_protocol:read(
            binary_protocol(AtLimit), {struct, struct, {?MODULE, 'Node'}})),
    ?assertMatch({_, ok}, thrift_protocol:skip(binary_protocol(AtLimit), struct)).

read_and_skip_agree_past_limit_test() ->
    PastLimit = node_chain(?DEFAULT_RECURSION_DEPTH + 1),
    ?assertError(
        {protocol_error, max_skip_depth_exceeded},
        thrift_protocol:read(
            binary_protocol(PastLimit), {struct, struct, {?MODULE, 'Node'}})),
    ?assertError(
        {protocol_error, max_skip_depth_exceeded},
        thrift_protocol:skip(binary_protocol(PastLimit), struct)).

read_list_depth_limit_test() ->
    %% A list level charges the list and its element type, so the struct
    %% chain reaches half the depth.
    AtLimit = binary_protocol(listnode_chain(?DEFAULT_RECURSION_DEPTH div 2)),
    ?assertMatch(
        {_, {ok, _}},
        thrift_protocol:read(AtLimit, {struct, struct, {?MODULE, 'ListNode'}})),
    PastLimit = binary_protocol(listnode_chain(?DEFAULT_RECURSION_DEPTH div 2 + 1)),
    ?assertError(
        {protocol_error, max_skip_depth_exceeded},
        thrift_protocol:read(PastLimit, {struct, struct, {?MODULE, 'ListNode'}})).

compact_read_depth_limit_test() ->
    AtLimit = compact_protocol(compact_node_chain(?DEFAULT_RECURSION_DEPTH)),
    ?assertMatch(
        {_, {ok, _}},
        thrift_protocol:read(AtLimit, {struct, struct, {?MODULE, 'Node'}})),
    PastLimit = compact_protocol(compact_node_chain(?DEFAULT_RECURSION_DEPTH + 1)),
    ?assertError(
        {protocol_error, max_skip_depth_exceeded},
        thrift_protocol:read(PastLimit, {struct, struct, {?MODULE, 'Node'}})).

read_ordinary_nesting_test() ->
    Proto = binary_protocol(node_chain(16)),
    ?assertMatch(
        {_, {ok, _}},
        thrift_protocol:read(Proto, {struct, struct, {?MODULE, 'Node'}})).

%% Framed transport frame size limit.

framed_negative_frame_size_test() ->
    {ok, Transport} = thrift_membuffer_transport:new(<<(-1):32/signed-big>>),
    {ok, Framed} = thrift_framed_transport:new(Transport),
    {_Framed1, Result} = thrift_transport:read_exact(Framed, 1),
    ?assertEqual(
        {error, {framing_error, negative_frame_size, -1}},
        Result).

framed_frame_size_limit_test() ->
    Max = ?DEFAULT_MAX_FRAME_SIZE,
    {ok, Transport} = thrift_membuffer_transport:new(<<(Max + 1):32/signed-big>>),
    {ok, Framed} = thrift_framed_transport:new(Transport),
    {_Framed1, Result} = thrift_transport:read_exact(Framed, 1),
    ?assertEqual(
        {error, {framing_error, frame_size_exceeds_maximum, Max + 1, Max}},
        Result).

framed_frame_size_limit_from_app_env_test() ->
    with_env(max_frame_size, 4, fun() ->
        {ok, Transport} = thrift_membuffer_transport:new(<<5:32/signed-big>>),
        {ok, Framed} = thrift_framed_transport:new(Transport),
        {_Framed1, Result} = thrift_transport:read_exact(Framed, 1),
        ?assertEqual(
            {error, {framing_error, frame_size_exceeds_maximum, 5, 4}},
            Result)
    end).

client_util_multiplexed_accepts_max_message_size_test() ->
    {ok, Listen} = gen_tcp:listen(0, [binary, {active, false}, {reuseaddr, true}]),
    {ok, Port} = inet:port(Listen),
    try
        {ok, Clients} = thrift_client_util:new_multiplexed(
            "127.0.0.1", Port, [], [{max_message_size, 4096}]),
        ?assertEqual([], Clients),
        case gen_tcp:accept(Listen, 5000) of
            {ok, Socket} -> gen_tcp:close(Socket);
            Error -> erlang:error({accept_failed, Error})
        end
    after
        gen_tcp:close(Listen)
    end.
