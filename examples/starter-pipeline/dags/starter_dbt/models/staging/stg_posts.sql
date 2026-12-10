select
    id::int as post_id,
    user_id::int as user_id,
    trim(title) as title,
    trim(body) as body
from {{ source('raw', 'posts') }}
