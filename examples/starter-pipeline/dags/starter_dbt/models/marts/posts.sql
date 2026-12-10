select
    post_id,
    user_id,
    title,
    body,
    length(body) as body_chars
from {{ ref('stg_posts') }}
