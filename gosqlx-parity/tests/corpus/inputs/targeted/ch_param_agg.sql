SELECT quantile(0.9)(latency_ms), topK(10)(url), quantiles(0.5, 0.99)(x) FROM requests
