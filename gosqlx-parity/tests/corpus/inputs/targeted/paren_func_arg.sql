SELECT COALESCE((a + b), 0), SUM((price * qty)) FROM line_items GROUP BY (customer_id)
