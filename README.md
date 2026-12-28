# Spotify Control Center

כלי גרפי עצמאי (PowerShell + WPF) שנכתב מחדש מאפס כדי להחליף את סקריפט ההתקנה `install.ps1` ואת פקודות ה-CLI המסובכות בממשק פשוט ונוח בלחיצת כפתור — **בלי לשנות את הקוד הקיים במערכת**.

## איך מפעילים? (לכל משתמש)

### אפשרות 1: הפעלה ישירה בפקודה אחת מ-PowerShell
```powershell
iwr -useb "https://raw.githubusercontent.com/Moticrovsagol/SpotifyControlCenter/main/SpotifyControlCenter.ps1" | iex
```

### אפשרות 2: קובץ יחיד להורדה והרצה (ללא חסימות ExecutionPolicy)
1. הורד את [`SpotifyControlCenter.cmd`](SpotifyControlCenter.cmd).
2. לחץ לחיצה כפולה להפעלה (מומלץ להפעיל כמשתמש רגיל, **לא** כמנהל).

### אפשרות 3: מתוך קבצי הפרויקט
לחץ לחיצה כפולה על `Launch.bat` (או על `SpotifyControlCenter.cmd`).

## כל האופציות שחולצו ונפתחות עבור Spotify:

### 1. התקנה, עדכונים ותחזוקה (Tab 1)
- **Install / Update Engine**: מתקין/מעדכן את מנוע ההתאמה ישירות מהגרסה הרשמית ב-GitHub (ללא הרצת `iex` על סקריפט חיצוני).
- **Install Marketplace**: מתקין את חנות התוספים וערכות הנושא בתוך ספוטייפיי.
- **Backup & Apply / Refresh / Restore / Clear**: גיבוי, החלה, רענון מהיר או שחזור מלא למצב המקורי של Spotify.
- **Block / Unblock Spotify Updates**: חסימה או ביטול חסימה של עדכונים אוטומטיים של Spotify.
- **Enable DevTools**: פתיחת כלי מפתחים (`Ctrl+Shift+I`) בתוך ספוטייפיי.
- **1-Click Presets**: הגדרות מוכנות מראש (מומלץ / פרטיות מקסימלית / מותאם לעברית RTL).

### 2. אופציות נסתרות בספוטייפיי ופרטיות (Tab 2)
- `experimental_features`: פותח תפריט "Experimental features" בתפריט הפרופיל בספוטייפיי.
- `home_config`: מאפשר עריכה וסידור מחדש של מדפי הבית (Home).
- `sidebar_config`: מאפשר הצמדה, הסתרה וסידור מחדש של סרגל הצד (Sidebar).
- `disable_sentry`: חוסם שליחת לוגים ושגיאות ל-Sentry ו-Qualaroo.
- `disable_ui_logging`: מפסיק מעקב קליקים וגלילה בממשק ספוטייפיי.
- `remove_rtl_rule`: מסיר חוקי CSS לכיווניות RTL (מומלץ להשאיר **כבוי** אם ספוטייפיי בעברית).
- `expose_apis`: חושף APIs פנימיים של ספוטייפיי לשימוש הרחבות.
- `inject_css`, `inject_theme_js`, `replace_colors`, `overwrite_assets`, `always_enable_devtools`, `check_spicetify_update`.

### 3. הרחבות ואפליקציות מותאמות (Tab 3)
סורק אוטומטית את כל ההרחבות המובנות והאישיות (`Extensions/*.js`) ואת האפליקציות (`CustomApps/*`) עם תיבות סימון וחיפוש:
- **Extensions**: `autoSkipExplicit.js`, `autoSkipVideo.js`, `bookmark.js`, `fullAppDisplay.js`, `keyboardShortcut.js`, `loopyLoop.js`, `popupLyrics.js`, `shuffle+.js`, `trashbin.js`, `webnowplaying.js` וכל הרחבה שתוסיף בעצמך.
- **Custom Apps**: `marketplace`, `lyrics-plus`, `new-releases`, `reddit`.

### 4. ערכות נושא ודגלי הפעלה (Tab 4)
- בחירת `current_theme` ו-`color_scheme` מתוך רשימה אוטומטית.
- עריכת `spotify_launch_flags` עם כפתורי הוספה מהירים (`--minimized`, `--disable-gpu`, `--force-device-scale-factor=1`).
- הצגת/עריכת נתיבי `spotify_path` ו-`prefs_path`.
