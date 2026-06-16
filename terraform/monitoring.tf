# SNS topic — the channel the alarm publishes to
resource "aws_sns_topic" "alerts" {
  name = "portfolio-alerts"
}

# Email subscription — you'll confirm via a link AWS emails you
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn     # the SNS topic above, by reference — needs its .arn
  protocol  = "email"
  endpoint  = var.alert_email           # your email, passed at runtime
}

# CloudWatch alarm — fires when CPU stays high
resource "aws_cloudwatch_metric_alarm" "high_cpu" {
  alarm_name          = "portfolio-web-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 60
  statistic           = "Average"
  threshold           = 70
  alarm_description   = "Web server CPU above 70% for 2 minutes"

  dimensions = {
    InstanceId = aws_instance.web.id  # which instance? the web server — needs its .id
  }

  alarm_actions = [aws_sns_topic.alerts.arn] # notify the SNS topic — needs its .arn, in a list
}