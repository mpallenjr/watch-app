# Run this manually if Rails commands don't work due to Ruby environment issues
# sqlite3 db/development.sqlite3 "CREATE TABLE movies (id INTEGER PRIMARY KEY AUTOINCREMENT, title VARCHAR NOT NULL, year INTEGER NOT NULL, director VARCHAR, poster_url VARCHAR, created_at DATETIME NOT NULL, updated_at DATETIME NOT NULL);"
# sqlite3 db/development.sqlite3 "CREATE UNIQUE INDEX index_movies_on_title_and_year ON movies(title, year);"
# sqlite3 db/development.sqlite3 "CREATE INDEX index_movies_on_title ON movies(title);"
# sqlite3 db/development.sqlite3 "CREATE INDEX index_movies_on_year ON movies(year);"
