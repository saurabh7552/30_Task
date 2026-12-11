SELECT host, quantileExact(0.5)(dur) AS p50 FROM r GROUP BY host ORDER BY p50 DESC
