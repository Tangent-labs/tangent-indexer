CREATE OR REPLACE FUNCTION points.compute_user_points(
  start_at timestamp,
  end_at timestamp
)
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  -- compute once, reused by both updates
  CREATE TEMP TABLE tmp_user_points_per_task ON COMMIT DROP AS
  SELECT * FROM points.get_user_points_per_task(start_at, end_at);

  -- only the (task, user) pairs of this window: a DISTINCT over the whole lp_user_tasks history timed out (57014)
  INSERT INTO points.lp_user_points (task_id, user_address, points, booster_points)
  SELECT DISTINCT task_id, user_address, 0, 0
  FROM tmp_user_points_per_task
  ON CONFLICT (task_id, user_address) DO NOTHING;

  -- tmp is grouped by godfather_id too, so one (user, task) can span 2 rows (segments before/after a referral):
  -- sum them, UPDATE ... FROM would otherwise apply only one of them
  UPDATE points.lp_user_points up
  SET
    points         =  up.points + pt.points,
    booster_points =  up.booster_points + pt.booster_points
  FROM (
    SELECT user_address, task_id, SUM(points) AS points, SUM(booster_points) AS booster_points
    FROM tmp_user_points_per_task
    GROUP BY user_address, task_id
  ) AS pt
  WHERE up.user_address = pt.user_address
    AND up.task_id      = pt.task_id;

  UPDATE points.user g
  SET lp_referral_points = g.lp_referral_points + agg.gdfp
  FROM (
    SELECT godfather_id, SUM(godfather_points) AS gdfp
    FROM tmp_user_points_per_task
    GROUP BY godfather_id
  ) AS agg
  WHERE g.id = agg.godfather_id;
END;
$$;
