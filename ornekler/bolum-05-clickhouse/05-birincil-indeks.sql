-- ClickHouse bu sorgu için tablonun hangi parçalarını okuyacak?
EXPLAIN indexes = 1
SELECT avg(Duration) FROM otel_traces WHERE ServiceName = 'odeme-api';
