"""`python -m pos.migrations [status|up]`: where the database at DATABASE_URL stands (see the package)."""

from . import main

raise SystemExit(main())
