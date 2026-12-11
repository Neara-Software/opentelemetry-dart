// Copyright 2021-2022 Workiva.
// Licensed under the Apache License, Version 2.0. Please see https://github.com/Workiva/opentelemetry-dart/blob/master/LICENSE for more information

@TestOn('vm')
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';
import 'package:http/http.dart';
import 'package:mocktail/mocktail.dart';
import 'package:logging/logging.dart';
import 'package:opentelemetry/api.dart' as api;
import 'package:opentelemetry/sdk.dart' as sdk;
import 'package:opentelemetry/src/sdk/common/limits.dart';
import 'package:opentelemetry/src/sdk/proto/opentelemetry/proto/collector/trace/v1/trace_service.pb.dart'
    as pb_trace_service;
import 'package:opentelemetry/src/sdk/proto/opentelemetry/proto/common/v1/common.pb.dart'
    as pb_common;
import 'package:opentelemetry/src/sdk/proto/opentelemetry/proto/resource/v1/resource.pb.dart'
    as pb_resource;
import 'package:opentelemetry/src/sdk/proto/opentelemetry/proto/trace/v1/trace.pb.dart'
    as pb;
import 'package:opentelemetry/src/sdk/trace/span.dart';
import 'package:test/test.dart';

import '../../mocks.dart';

void main() {
  final uri =
      Uri.parse('https://example.test/s/opentelemetry-collector/v1/traces');

  group('backoff', backoffTests);
  group('attribute values', attributeValueTests);

  group('Send spans with success - ', () {
    late MockHttpClient mockClient;
    setUp(() {
      mockClient = MockHttpClient();
      when(() => mockClient.post(uri,
              body: any(named: 'body'), headers: any(named: 'headers')))
          .thenAnswer((_) async => Response('', 200));
    });

    tearDown(() {
      reset(mockClient);
    });

    test('sends spans', () {
      final resource =
          sdk.Resource([api.Attribute.fromString('service.name', 'bar')]);
      final instrumentationLibrary = sdk.InstrumentationScope(
          'library_name', 'library_version', 'url://schema', []);
      final limits = sdk.SpanLimits(maxNumAttributeLength: 5);
      final span1 = Span(
          'foo',
          api.SpanContext(api.TraceId([1, 2, 3]), api.SpanId([7, 8, 9]),
              api.TraceFlags.none, api.TraceState.empty()),
          api.SpanId([4, 5, 6]),
          [],
          sdk.DateTimeTimeProvider(),
          resource,
          instrumentationLibrary,
          api.SpanKind.client,
          [],
          sdk.SpanLimits(),
          sdk.DateTimeTimeProvider().now)
        ..setAttributes([api.Attribute.fromString('foo', 'bar')])
        ..end();
      final span2 = Span(
          'baz',
          api.SpanContext(api.TraceId([1, 2, 3]), api.SpanId([10, 11, 12]),
              api.TraceFlags.none, api.TraceState.empty()),
          api.SpanId([4, 5, 6]),
          [],
          sdk.DateTimeTimeProvider(),
          resource,
          instrumentationLibrary,
          api.SpanKind.internal,
          applyLinkLimits([
            api.SpanLink(span1.spanContext, attributes: [
              api.Attribute.fromString('longKey',
                  'I am very long with maxNumAttributeLength: 5 limitation!')
            ]),
          ], limits),
          limits,
          sdk.DateTimeTimeProvider().now)
        ..setAttributes([api.Attribute.fromBoolean('bool', true)])
        ..addEvent('testEvent',
            timestamp: sdk.DateTimeTimeProvider().now,
            attributes: [api.Attribute.fromString('foo', 'bar')])
        ..end();

      sdk.CollectorExporter(uri, httpClient: mockClient).export([span1, span2]);

      final expectedBody =
          pb_trace_service.ExportTraceServiceRequest(resourceSpans: [
        pb.ResourceSpans(
            resource: pb_resource.Resource(attributes: [
              pb_common.KeyValue(
                  key: 'service.name',
                  value: pb_common.AnyValue(stringValue: 'bar'))
            ]),
            scopeSpans: [
              pb.ScopeSpans(
                  spans: [
                    pb.Span(
                        traceId: [1, 2, 3],
                        spanId: [7, 8, 9],
                        traceState: '',
                        parentSpanId: [4, 5, 6],
                        name: 'foo',
                        kind: pb.Span_SpanKind.SPAN_KIND_CLIENT,
                        startTimeUnixNano: span1.startTime,
                        endTimeUnixNano: span1.endTime,
                        attributes: [
                          pb_common.KeyValue(
                              key: 'foo',
                              value: pb_common.AnyValue(stringValue: 'bar'))
                        ],
                        droppedAttributesCount: 0,
                        status: pb.Status(
                            code: pb.Status_StatusCode.STATUS_CODE_UNSET,
                            message: ''),
                        flags: 0),
                    pb.Span(
                        traceId: [1, 2, 3],
                        spanId: [10, 11, 12],
                        traceState: '',
                        parentSpanId: [4, 5, 6],
                        name: 'baz',
                        kind: pb.Span_SpanKind.SPAN_KIND_INTERNAL,
                        startTimeUnixNano: span2.startTime,
                        endTimeUnixNano: span2.endTime,
                        attributes: [
                          pb_common.KeyValue(
                              key: 'bool',
                              value: pb_common.AnyValue(boolValue: true))
                        ],
                        droppedAttributesCount: 0,
                        events: [
                          pb.Span_Event(
                            timeUnixNano: span2.events.first.timestamp,
                            name: 'testEvent',
                            attributes: [
                              pb_common.KeyValue(
                                  key: 'foo',
                                  value: pb_common.AnyValue(stringValue: 'bar'))
                            ],
                            droppedAttributesCount: 0,
                          )
                        ],
                        droppedEventsCount: 0,
                        status: pb.Status(
                            code: pb.Status_StatusCode.STATUS_CODE_UNSET,
                            message: ''),
                        links: [
                          pb.Span_Link(
                              traceId: [1, 2, 3],
                              spanId: [7, 8, 9],
                              traceState: '',
                              attributes: [
                                pb_common.KeyValue(
                                    key: 'longKey',
                                    value: pb_common.AnyValue(
                                        stringValue: 'I am '))
                              ],
                              droppedAttributesCount: 0,
                              flags: 0)
                        ],
                        droppedLinksCount: 0,
                        flags: 0)
                  ],
                  scope: pb_common.InstrumentationScope(
                      name: 'library_name', version: 'library_version'))
            ])
      ]);

      final verifyResult = verify(() => mockClient.post(uri,
          body: captureAny(named: 'body'),
          headers: {'Content-Type': 'application/x-protobuf'}))
        ..called(1);
      final captured = verifyResult.captured;

      final traceRequest =
          pb_trace_service.ExportTraceServiceRequest.fromBuffer(
              captured[0] as Uint8List);
      expect(traceRequest, equals(expectedBody));
    });

    test('does not send spans when shutdown', () async {
      final span = Span(
          'foo',
          api.SpanContext(api.TraceId([1, 2, 3]), api.SpanId([7, 8, 9]),
              api.TraceFlags.none, api.TraceState.empty()),
          api.SpanId([4, 5, 6]),
          [],
          sdk.DateTimeTimeProvider(),
          sdk.Resource([]),
          sdk.InstrumentationScope(
              'library_name', 'library_version', 'url://schema', []),
          api.SpanKind.internal,
          [],
          sdk.SpanLimits(),
          sdk.DateTimeTimeProvider().now)
        ..end();
      sdk.CollectorExporter(uri, httpClient: mockClient)
        ..shutdown()
        ..export([span]);

      verify(() => mockClient.close()).called(1);
      verifyNever(() => mockClient.post(uri,
          body: anything, headers: {'Content-Type': 'application/x-protobuf'}));
    });

    test('supplies HTTP headers', () async {
      final span = Span(
          'foo',
          api.SpanContext(api.TraceId([1, 2, 3]), api.SpanId([7, 8, 9]),
              api.TraceFlags.none, api.TraceState.empty()),
          api.SpanId([4, 5, 6]),
          [],
          sdk.DateTimeTimeProvider(),
          sdk.Resource([]),
          sdk.InstrumentationScope(
              'library_name', 'library_version', 'url://schema', []),
          api.SpanKind.internal,
          [],
          sdk.SpanLimits(),
          sdk.DateTimeTimeProvider().now)
        ..end();

      final suppliedHeaders = {
        'header-param-key-1': 'header-param-value-1',
        'header-param-key-2': 'header-param-value-2',
      };
      final expectedHeaders = {
        'Content-Type': 'application/x-protobuf',
        ...suppliedHeaders,
      };

      sdk.CollectorExporter(uri,
              httpClient: mockClient, headers: suppliedHeaders)
          .export([span]);

      verify(() =>
              mockClient.post(uri, body: anything, headers: expectedHeaders))
          .called(1);
    });

    test('does not supply HTTP headers', () async {
      final span = Span(
          'foo',
          api.SpanContext(api.TraceId([1, 2, 3]), api.SpanId([7, 8, 9]),
              api.TraceFlags.none, api.TraceState.empty()),
          api.SpanId([4, 5, 6]),
          [],
          sdk.DateTimeTimeProvider(),
          sdk.Resource([]),
          sdk.InstrumentationScope(
              'library_name', 'library_version', 'url://schema', []),
          api.SpanKind.internal,
          [],
          sdk.SpanLimits(),
          sdk.DateTimeTimeProvider().now)
        ..end();

      final expectedHeaders = {'Content-Type': 'application/x-protobuf'};

      sdk.CollectorExporter(uri, httpClient: mockClient).export([span]);

      verify(() =>
              mockClient.post(uri, body: anything, headers: expectedHeaders))
          .called(1);
    });
  });

  group('Send spans with failure - ', () {
    late MockHttpClient mockClient;
    final waitSeconds = Duration(seconds: 2);
    setUp(() {
      mockClient = MockHttpClient();
      when(() => mockClient.post(uri,
              body: any(named: 'body'), headers: any(named: 'headers')))
          .thenAnswer((_) async => Response('', 403));
    });

    tearDown(() {
      reset(mockClient);
    });
    test('shows a warning log when export has exceptions', () async {
      final span = Span(
          'foo',
          api.SpanContext(api.TraceId([1, 2, 3]), api.SpanId([7, 8, 9]),
              api.TraceFlags.none, api.TraceState.empty()),
          api.SpanId([4, 5, 6]),
          [],
          sdk.DateTimeTimeProvider(),
          sdk.Resource([]),
          sdk.InstrumentationScope(
              'library_name', 'library_version', 'url://schema', []),
          api.SpanKind.internal,
          [],
          sdk.SpanLimits(),
          sdk.DateTimeTimeProvider().now)
        ..end();

      when(() => mockClient.post(uri,
              body: any(named: 'body'),
              headers: {'Content-Type': 'application/x-protobuf'}))
          .thenThrow(Exception('Failed to connect'));

      final records = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(records.add);
      sdk.CollectorExporter(uri, httpClient: mockClient).export([span]);
      await Future.delayed(waitSeconds);
      await sub.cancel();
      verify(() => mockClient.post(uri,
          body: anything,
          headers: {'Content-Type': 'application/x-protobuf'})).called(1);

      expect(records, hasLength(1));
      expect(records[0].level, equals(Level.WARNING));
    });

    test('client not return 200, retryable', () async {
      final span = Span(
          'foo',
          api.SpanContext(api.TraceId([1, 2, 3]), api.SpanId([7, 8, 9]),
              api.TraceFlags.none, api.TraceState.empty()),
          api.SpanId([4, 5, 6]),
          [],
          sdk.DateTimeTimeProvider(),
          sdk.Resource([]),
          sdk.InstrumentationScope(
              'library_name', 'library_version', 'url://schema', []),
          api.SpanKind.internal,
          [],
          sdk.SpanLimits(),
          sdk.DateTimeTimeProvider().now)
        ..end();

      when(() => mockClient.post(uri,
              body: any(named: 'body'),
              headers: {'Content-Type': 'application/x-protobuf'}))
          .thenAnswer((_) async => Response('Service unAvailable', 503));

      final expectedHeaders = {'Content-Type': 'application/x-protobuf'};
      sdk.CollectorExporter(uri, httpClient: mockClient).export([span]);
      await Future.delayed(waitSeconds);

      verify(() =>
              mockClient.post(uri, body: anything, headers: expectedHeaders))
          .called(3);
    });

    test('client not return 200, nonRetryable', () async {
      final span = Span(
          'foo',
          api.SpanContext(api.TraceId([1, 2, 3]), api.SpanId([7, 8, 9]),
              api.TraceFlags.none, api.TraceState.empty()),
          api.SpanId([4, 5, 6]),
          [],
          sdk.DateTimeTimeProvider(),
          sdk.Resource([]),
          sdk.InstrumentationScope(
              'library_name', 'library_version', 'url://schema', []),
          api.SpanKind.internal,
          [],
          sdk.SpanLimits(),
          sdk.DateTimeTimeProvider().now)
        ..end();

      when(() => mockClient.post(uri,
              body: any(named: 'body'),
              headers: {'Content-Type': 'application/x-protobuf'}))
          .thenAnswer((_) async => Response('Service unAvailable', 400));

      final expectedHeaders = {'Content-Type': 'application/x-protobuf'};
      sdk.CollectorExporter(uri, httpClient: mockClient).export([span]);
      await Future.delayed(waitSeconds);

      verify(() =>
              mockClient.post(uri, body: anything, headers: expectedHeaders))
          .called(1);
    });
  });
}

void backoffTests() {
  final uri = Uri.parse('https://example.test/v1/traces');
  final span = Span(
      'foo',
      api.SpanContext(api.TraceId([1, 2, 3]), api.SpanId([7, 8, 9]),
          api.TraceFlags.sampled, api.TraceState.empty()),
      api.SpanId([4, 5, 6]),
      [],
      sdk.DateTimeTimeProvider(),
      sdk.Resource([]),
      sdk.InstrumentationScope('library_name', 'library_version', '', []),
      api.SpanKind.client,
      [],
      sdk.SpanLimits(),
      sdk.DateTimeTimeProvider().now)
    ..end();

  late MockHttpClient mockClient;
  late sdk.CollectorExporter exporter;
  setUp(() {
    mockClient = MockHttpClient();
    exporter = sdk.CollectorExporter(uri, httpClient: mockClient);
  });
  tearDown(() => exporter.shutdown());

  void respond(Future<Response> Function() answer) => when(() => mockClient
          .post(uri, body: any(named: 'body'), headers: any(named: 'headers')))
      .thenAnswer((_) => answer());

  Future<void> expectPostsAfterTwoExports(int posts) async {
    await exporter.export([span]);
    await exporter.export([span]);
    verify(() => mockClient.post(uri,
        body: any(named: 'body'), headers: any(named: 'headers'))).called(posts);
  }

  test('keeps sending after success', () async {
    respond(() async => Response('', 200));
    await expectPostsAfterTwoExports(2);
  });

  test('keeps sending after a non-retryable rejection', () async {
    respond(() async => Response('', 400));
    await expectPostsAfterTwoExports(2);
  });

  test('backs off after a network failure', () async {
    respond(() => Future.error(ClientException('stalled')));
    await expectPostsAfterTwoExports(1);
  });
}

void attributeValueTests() {
  final uri = Uri.parse('https://example.test/v1/traces');
  late MockHttpClient mockClient;
  setUp(() {
    mockClient = MockHttpClient();
    when(() => mockClient.post(uri,
            body: any(named: 'body'), headers: any(named: 'headers')))
        .thenAnswer((_) async => Response('', 200));
  });

  /// Exports one span with [attribute] and returns the value the collector
  /// receives for it.
  Future<pb_common.AnyValue> exported(api.Attribute attribute) async {
    final span = Span(
        'foo',
        api.SpanContext(api.TraceId([1, 2, 3]), api.SpanId([7, 8, 9]),
            api.TraceFlags.sampled, api.TraceState.empty()),
        api.SpanId([4, 5, 6]),
        [],
        sdk.DateTimeTimeProvider(),
        sdk.Resource([]),
        sdk.InstrumentationScope('library_name', 'library_version', '', []),
        api.SpanKind.client,
        [],
        sdk.SpanLimits(),
        sdk.DateTimeTimeProvider().now)
      ..setAttribute(attribute)
      ..end();
    await sdk.CollectorExporter(uri, httpClient: mockClient).export([span]);
    final body = verify(() => mockClient.post(uri,
        body: captureAny(named: 'body'),
        headers: any(named: 'headers'))).captured.single as Uint8List;
    final attributes =
        pb_trace_service.ExportTraceServiceRequest.fromBuffer(body)
            .resourceSpans
            .single
            .scopeSpans
            .single
            .spans
            .single
            .attributes;
    expect(attributes.map((a) => a.key), [attribute.key]);
    return attributes.single.value;
  }

  pb_common.AnyValue array(List<pb_common.AnyValue> values) =>
      pb_common.AnyValue(arrayValue: pb_common.ArrayValue(values: values));

  test('a string', () async {
    expect(await exported(api.Attribute.fromString('k', 'a')),
        pb_common.AnyValue(stringValue: 'a'));
  });

  test('a bool', () async {
    expect(await exported(api.Attribute.fromBoolean('k', true)),
        pb_common.AnyValue(boolValue: true));
  });

  test('an int', () async {
    expect(await exported(api.Attribute.fromInt('k', 3)),
        pb_common.AnyValue(intValue: Int64(3)));
  });

  test('a double', () async {
    expect(await exported(api.Attribute.fromDouble('k', 1.5)),
        pb_common.AnyValue(doubleValue: 1.5));
  });

  test('a string list, with its items', () async {
    final value = await exported(
        api.Attribute.fromStringList('k', ['internal', 'options']));
    expect(value.hasArrayValue(), isTrue);
    expect(value.arrayValue.values.map((v) => v.stringValue),
        ['internal', 'options']);
    expect(
        value,
        array([
          pb_common.AnyValue(stringValue: 'internal'),
          pb_common.AnyValue(stringValue: 'options'),
        ]));
  });

  test('a bool list', () async {
    expect(
        await exported(api.Attribute.fromBooleanList('k', [true, false])),
        array([
          pb_common.AnyValue(boolValue: true),
          pb_common.AnyValue(boolValue: false),
        ]));
  });

  test('an int list', () async {
    expect(
        await exported(api.Attribute.fromIntList('k', [3, -4])),
        array([
          pb_common.AnyValue(intValue: Int64(3)),
          pb_common.AnyValue(intValue: Int64(-4)),
        ]));
  });

  test('a double list', () async {
    expect(
        await exported(api.Attribute.fromDoubleList('k', [1.5, 2.0])),
        array([
          pb_common.AnyValue(doubleValue: 1.5),
          pb_common.AnyValue(doubleValue: 2.0),
        ]));
  });

  test('an empty string list', () async {
    expect(await exported(api.Attribute.fromStringList('k', [])), array([]));
  });

  test('an empty bool list', () async {
    expect(await exported(api.Attribute.fromBooleanList('k', [])), array([]));
  });

  test('an empty int list', () async {
    expect(await exported(api.Attribute.fromIntList('k', [])), array([]));
  });

  test('an empty double list', () async {
    expect(await exported(api.Attribute.fromDoubleList('k', [])), array([]));
  });
}
