# Movie Caching System

## Overview
This system caches movie metadata and poster URLs to avoid hitting the OMDB API limit (1000 requests/day).

## How It Works

### 1. Cache-First Approach
- When searching for a movie, check the local database first
- If found with poster URL, use cached data (no API call)
- If not found or no poster URL, fetch from OMDB API
- Cache the result for future searches

### 2. Database Schema
```sql
CREATE TABLE movies (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title VARCHAR NOT NULL,
  year INTEGER NOT NULL,
  director VARCHAR,
  poster_url VARCHAR,
  created_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL
);
```

### 3. Key Features
- **Title normalization**: All titles stored in UPPERCASE to prevent duplicates
- **Case-insensitive search**: "toy story", "Toy Story", "TOY STORY" all match the same record
- **Unique constraint**: One entry per title/year combination (case-insensitive)
- **Poster URL updates**: Can update poster URL if initially missing
- **Director caching**: Also caches director information from OMDB
- **Display formatting**: Shows titles in proper case (Title Case) in UI

### 4. API Usage Optimization
- **First search**: Uses 1 OMDB API call
- **Subsequent searches**: Uses 0 API calls (cached)
- **Daily limit**: 1000 unique movies per day (vs unlimited repeats)

### 5. Admin Interface
- Visit `/movies` to see all cached movies
- Shows poster availability status
- Displays cached metadata

## Usage Examples

### Controller Logic
```ruby
# Check cache first
cached_movie = Movie.find_by_title_and_year(title, year)
if cached_movie&.poster_url.present?
  return cached_movie.poster_url  # No API call!
end

# Fetch from OMDB and cache
poster_url = fetch_from_omdb(title, year)
Movie.create(title: title, year: year, poster_url: poster_url)
```

### Model Methods
```ruby
# Find existing movie (case insensitive)
Movie.find_by_title_and_year("Toy Story", 1995)  # Finds "TOY STORY"
Movie.find_by_title_and_year("toy story", 1995)  # Finds "TOY STORY"
Movie.find_by_title_and_year("TOY STORY", 1995)  # Finds "TOY STORY"

# Create or update with poster (normalizes title)
Movie.find_or_create_with_poster("Toy Story", 1995, "John Lasseter", "poster.jpg")
# Creates record with title: "TOY STORY"

# Display title in proper case
movie.display_title  # Returns "Toy Story" (from stored "TOY STORY")
```

## Benefits
- ✅ **API Limit Protection**: Never exceed 1000 requests/day
- ✅ **Faster Response**: Cached results load instantly
- ✅ **Cost Effective**: Reduces API usage
- ✅ **Reliable**: Works even if OMDB is down
- ✅ **Admin Visibility**: See what's cached at `/movies`
- ✅ **No Duplicates**: Case-insensitive normalization prevents duplicate entries
- ✅ **Clean UI**: Titles display in proper case regardless of input format

## Database Setup
The movies table is automatically created when the app runs, or manually:
```bash
sqlite3 db/development.sqlite3 < db/setup_movies_table.sql
```
