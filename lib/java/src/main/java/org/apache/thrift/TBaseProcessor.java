package org.apache.thrift;

import static dev.vality.woody.api.trace.context.TraceContext.getCurrentTraceData;

import dev.vality.woody.api.trace.MetadataProperties;
import java.util.Collections;
import java.util.Map;
import org.apache.thrift.protocol.TMessage;
import org.apache.thrift.protocol.TMessageType;
import org.apache.thrift.protocol.TProtocol;
import org.apache.thrift.protocol.TProtocolUtil;
import org.apache.thrift.protocol.TType;

public abstract class TBaseProcessor<I> implements TProcessor {
  private static final ThreadLocal<Boolean> WOODY_ERRORS = new ThreadLocal<>();

  private final I iface;
  private final Map<String, ProcessFunction<I, ? extends TBase, ? extends TBase>> processMap;

  protected TBaseProcessor(
      I iface,
      Map<String, ProcessFunction<I, ? extends TBase, ? extends TBase>> processFunctionMap) {
    this.iface = iface;
    this.processMap = processFunctionMap;
  }

  public Map<String, ProcessFunction<I, ? extends TBase, ? extends TBase>> getProcessMapView() {
    return Collections.unmodifiableMap(processMap);
  }

  @Override
  public void process(TProtocol in, TProtocol out) throws TException {
    TMessage msg = in.readMessageBegin();
    getCurrentTraceData()
        .getServiceSpan()
        .getMetadata()
        .putValue(MetadataProperties.CALL_NAME, msg.name);
    ProcessFunction fn = processMap.get(msg.name);
    if (fn == null) {
      TProtocolUtil.skip(in, TType.STRUCT);
      in.readMessageEnd();
      TApplicationException x =
          new TApplicationException(
              TApplicationException.UNKNOWN_METHOD, "Invalid method name: '" + msg.name + "'");
      if (propagatesWoodyErrors()) {
        throw x;
      }
      out.writeMessageBegin(new TMessage(msg.name, TMessageType.EXCEPTION, msg.seqid));
      x.write(out);
      out.writeMessageEnd();
      out.getTransport().flush();
    } else {
      fn.process(msg.seqid, in, out, iface);
    }
  }

  /** Let Woody's servlet interceptor translate processor errors at the HTTP boundary. */
  public static void processWithWoodyErrors(TProcessor processor, TProtocol in, TProtocol out)
      throws TException {
    if (propagatesWoodyErrors()) {
      processor.process(in, out);
      return;
    }
    WOODY_ERRORS.set(true);
    try {
      processor.process(in, out);
    } finally {
      WOODY_ERRORS.remove();
    }
  }

  static boolean propagatesWoodyErrors() {
    return Boolean.TRUE.equals(WOODY_ERRORS.get());
  }

}
