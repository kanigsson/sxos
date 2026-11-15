--  sxos: mount the card, list /Books, load the font faces from /Fonts into
--  PSRAM, and run the screens.
--
--  Library: the nav buttons move the selection, a tap selects a book and a
--  tap on the selected one opens it.  Reader: Right or a tap on the right
--  two thirds turns forward, Left or a tap on the left third back; a tap on
--  the top band opens the menu over the page, whose Library button closes
--  the book.  Contents, opened from the menu (EPUBs only): the book's table
--  of contents on the page of the entry being read; the nav buttons move
--  the selection, a tap selects an entry and a tap on the selected one goes
--  there; Back returns to the page.  Settings, opened from the Library's footer or the Reader's
--  menu: the reading face and size (the nav buttons change the size), and
--  whether the book's text is grey (anti-aliased, X4_Display.Show_Grey);
--  they are kept in internal flash, and a change of face or size re-lays
--  out the open book at its position.  Each book's position is saved to internal flash
--  (Device_Store) when the book is closed and a few seconds after the last
--  page turn, and a book reopens where it was left.  The open book is also
--  kept there (Last_Book_Key), and every boot reopens it: waking, turning
--  on, or after a power cut.  A press of the power button, or ten minutes
--  without input, puts the reader into deep sleep with a sleep screen on
--  the glass; the power button wakes it.  Holding the power button turns
--  the reader off; holding it again turns it on.  The first screen is a
--  full refresh, opening a book a clean one, and everything else a fast
--  (DU) update.
with Interfaces;     use Interfaces;
with Application_IO; use Application_IO;
with Power_IO;

with Display_IO;
with Touch_IO;
with Bitmap_Text;
with Bytes;
with Card;
with Card_Books;
with Card_Hyphens;
with Card_Library;
with Card_Reader;
with Device_Store;
with Fallback;
with Font_Catalog;
with Font_Loader;
with Gauge;
with Glyph_Cache;
with Int_Flash;
with Library_View;
with Lockup;
with Mono_Frame;
with Power;
with Reader_View;
with Reading_Settings;
with Settings_View;
with Shelf;
with Sleep_View;
with Status_Bar;
with Store_Record;
with Toc_View;
with Truetype;
with X4_Display;
with X4_Touch;

package body Application
  with
    SPARK_Mode    => On,
    Refined_State =>
      (State =>
         (Screen,
          Volume,
          Faces,
          Books,
          All_Books,
          Folder,
          Folder_Last,
          Masks,
          UI_Font,
          Have_Font,
          UI_Face,
          Read_Font,
          Read_Face,
          Read_Data,
          Fb_Font,
          Fb_Face,
          Fb_Data,
          Prefs,
          Selected,
          Touch_OK,
          Current,
          Toc_Selected,
          Toc_Here,
          Back_To,
          Before,
          Face_Loaded,
          Reading_Pos,
          Open_Index,
          Unsaved,
          Turned,
          Last_Input,
          Left,
          Right,
          Power_Key,
          Power_Pending,
          Power_Down,
          Started))
is
   subtype Time is Unsigned_64;
   subtype Time_Span is Unsigned_64;
   Time_First : constant Time := 0;
   function Seconds (N : Natural) return Time_Span
   is (Unsigned_64 (N) * 1000);
   function Milliseconds (N : Natural) return Time_Span
   is (Unsigned_64 (N));
   package FS renames Card.FS;
   package Scan renames Card_Library;
   use type FS.Mount_Status;
   use type Scan.Scan_Status;
   use type Card_Books.Status;

   --  X4 Pro nav keys: plain active-low buttons with internal pull-ups.
   --  Left is up/previous, Right is down/next.
   Left_Pin  : constant Application_IO.Button := Application_IO.Left;
   Right_Pin : constant Application_IO.Button := Application_IO.Right;

   --  Large objects live at library level or on the heap, off the device's
   --  64 KB environment stack. Each heap object has a single owning pointer.
   Screen  : Mono_Frame.Frame := (others => 255);
   Volume  : FS.Volume;
   Faces   : Font_Catalog.List;
   type Shelf_Access is access Shelf.List;
   Books   : Shelf_Access := new Shelf.List;
   All_Books : not null Shelf_Access := new Shelf.List;
   Folder : String (1 .. Shelf.Max_Name) := (others => ' ');
   Folder_Last : Shelf.Name_Length := 0;
   type Masks_Access is access Mono_Frame.Grey_Masks;
   Masks   : Masks_Access :=
     new Mono_Frame.Grey_Masks'(others => (others => 255));
   Started : Boolean := False;
   use type Truetype.Data_Ref;

   --  The interface face (the default one, fixed) and the reading face (a
   --  setting).  Read_Data is the reading face's storage handle, or No_Data when
   --  it is the interface face.
   UI_Font   : Truetype.Font;
   Have_Font : Boolean := False;
   UI_Face   : Font_Catalog.Count_Type := 0;
   Read_Font : Truetype.Font;
   Read_Face : Font_Catalog.Count_Type := 0;
   Read_Data : Truetype.Data_Ref;
   --  A face loaded only as the fallback (see Fallback), when neither of
   --  the two above has Hangul; Fb_Face is 0 and Fb_Data No_Data otherwise.
   Fb_Font   : Truetype.Font;
   Fb_Face   : Font_Catalog.Count_Type := 0;
   Fb_Data   : Truetype.Data_Ref;
   Prefs     : Reading_Settings.Values;
   Selected  : Natural := 0;
   Touch_OK  : Boolean := False;

   Current : Mode := Library;

   --  While in Contents: the selected entry, and the one being read (0:
   --  none).
   Toc_Selected : Natural := 0;
   Toc_Here     : Natural := 0;

   --  While in Settings: the screen to return to (Library or Reading), the
   --  settings on the way in, and whether the reading face was reloaded.
   Back_To     : Mode := Library;
   Before      : Reading_Settings.Values;
   Face_Loaded : Boolean := False;
   --  With Back_To = Reading: where the book was.  A face change closes
   --  the book (Make_Room); Close_Settings opens it again there.
   Reading_Pos : Card_Reader.Position;

   --  The open book, and whether its position has changed since it was
   --  last saved (then Turned is the time of the last page turn).
   Open_Index : Natural := 0;
   Unsaved    : Boolean := False;
   Turned     : Time := Time_First;

   --  Save this long after the last page turn, to spare the flash.
   Save_Delay : constant Time_Span := Seconds (4);

   --  With no input for this long, the reader goes to sleep.
   Idle_Limit : constant Time_Span := Seconds (10 * 60);
   Last_Input : Time := Time_First;

   --  Held this long, the power button turns the reader off; released
   --  sooner, it puts it to sleep.
   Power_Off_Hold : constant Time_Span := Milliseconds (1500);

   --  Debounced, edge-triggered button scan at a fixed poll cadence.
   type Button_State is record
      Pressed : Boolean := False;
      Ticks   : Natural range 0 .. 2 := 0;
   end record;
   Left, Right, Power_Key : Button_State;

   --  The power button went down at Power_Down and has not been acted on.
   Power_Pending : Boolean := False;
   Power_Down    : Time := Time_First;

   function Clock return Time
   with Side_Effects;
   function Clock return Time is
      Now : Time;
   begin
      Now := Power_IO.Milliseconds;
      return Now;
   end Clock;
   function Data_Valid return Boolean
   with Ghost;
   function Data_Valid return Boolean
   is (Books /= null
       and then Masks /= null
       and then Selected <= Books.Count
       and then Open_Index <= Books.Count
       and then UI_Face <= Faces.Count
       and then Read_Face <= Faces.Count
       and then Fb_Face <= Faces.Count
       and then (if Have_Font then UI_Face > 0 and then Read_Face > 0)
       and then Card_Reader.Consistent
       and then (if Card_Reader.Is_Open then Open_Index > 0));

   function Display_Ready return Boolean
   with Ghost;
   function Display_Ready return Boolean
   is (Display_IO.Initialized and then not Display_IO.Selected);

   function Usable return Boolean
   with Ghost;
   function Usable return Boolean
   is (Data_Valid and then Have_Font and then Display_Ready);

   function Session_Valid return Boolean
   with Ghost, Pre => Data_Valid;
   function Session_Valid return Boolean
   is ((if Current = Library or else (Current = Settings and then Back_To /= Reading)
        then not Card_Reader.Is_Open)
       and then (if Current in Reading | Menu | Contents then Card_Reader.Is_Open)
       and then
         (if Current = Contents
          then Toc_Selected <= Card_Reader.Contents_Count)
       and then
         (if Current = Settings and then Back_To = Reading then Open_Index > 0)
       and then (if Unsaved then Card_Reader.Is_Open));

   function Consistent return Boolean
   is (Data_Valid
       and then not Touch_IO.Selected
       and then
         (if Started
          then Usable and then Session_Valid
          else
            not Have_Font
            and then UI_Face = 0
            and then Read_Face = 0
            and then Fb_Face = 0
            and then Selected = 0
            and then Open_Index = 0
            and then Current = Library
            and then not Card_Reader.Is_Open
            and then not Unsaved));
   function Ready return Boolean
   is (Started);

   function Ms_Since (T : Time) return Integer
   with Side_Effects;
   function Ms_Since (T : Time) return Integer is
      Now : Time;
   begin
      Now := Clock;
      return Integer (Unsigned_64'Min (Now - T, Unsigned_64 (Integer'Last)));
   end Ms_Since;

   procedure Log_Elapsed (T : Time) is
      Elapsed : Integer;
   begin
      Elapsed := Ms_Since (T);
      Put (Elapsed);
   end Log_Elapsed;

   procedure Log_Heap is
      Free : Natural;
   begin
      Free := Heap_Free;
      Put (Free / 1024);
   end Log_Heap;

   package Code_Fonts is new Font_Loader (FS, Scan.Code_Fonts_Folder);
   package Fonts is new Font_Loader (FS, Scan.Fonts_Folder);

   procedure Log_Font (Face : Font_Catalog.Index; T0 : Time; Ok : Boolean)
   with Pre => Face <= Faces.Count
   is
   begin
      Put ("[font] " & Font_Catalog.File_Name (Faces, Face) & ": ");
      Put (Faces.Faces (Face).Size'Image);
      Put (" bytes in ");
      Log_Elapsed (T0);
      Put (if Ok then " ms" else " ms, but it did not load");
      Put (", heap free ");
      Log_Heap;
      Put_Line (" KB");
   end Log_Font;

   procedure Load_UI_Font (Face : Font_Catalog.Index)
   with
     Pre  => Data_Valid and then Face <= Faces.Count,
     Post =>
       Data_Valid
       and then
         (if not Have_Font
          then UI_Face = UI_Face'Old and then Read_Face = Read_Face'Old)
   is
      T0 : Time;
   begin
      T0 := Clock;
      Fonts.Load (Volume, Faces, Face, UI_Font, Have_Font);
      Log_Font (Face, T0, Have_Font);
      if Have_Font then
         UI_Face := Face;
         Read_Font := UI_Font;
         Read_Face := Face;
      end if;
   end Load_UI_Font;

   --  Set the fallback chain for the current faces, loading a face with
   --  Hangul when neither the interface nor the reading face has it.
   procedure Choose_Fallback with Pre => Data_Valid, Post => Data_Valid is
      T0  : Time;
      Was : constant Font_Catalog.Count_Type := Fb_Face;
   begin
      T0 := Clock;
      Fonts.Choose_Fallback
        (Volume,
         Faces,
         Fallback.Probe,
         UI_Font,
         Read_Font,
         Read_Face,
         Fb_Font,
         Fb_Data,
         Fb_Face);
      if Fb_Face /= Was and then Fb_Face /= 0 then
         Log_Font (Fb_Face, T0, True);
      end if;
      Put ("[font] fallback:");
      Put (Fallback.Count);
      Put_Line
        (if Fb_Face /= 0
         then
           " faces, "
           & Font_Catalog.File_Name (Faces, Fb_Face)
           & " loaded for it"
         else " faces");
   end Choose_Fallback;

   --  Make Face the reading face, loading it unless it is already in
   --  memory (the interface or the fallback face), and choose the fallback
   --  again.  Two large faces (Korean ones are 2-4 MB) need not fit side
   --  by side, so the old reading face is freed first: if the new one does
   --  not load, the interface face becomes the reading face.
   procedure Set_Read_Face (Face : Font_Catalog.Index; Ok : out Boolean)
   with
     Pre  => Data_Valid and then Have_Font and then Face <= Faces.Count,
     Post => Data_Valid and then Have_Font
   is
      T0       : Time;
      New_Font : Truetype.Font;
      New_Data : Truetype.Data_Ref;
   begin
      T0 := Clock;
      Ok := True;
      if Face = Read_Face then
         return;
      end if;
      --  A later face may be loaded at a freed buffer's address: forget
      --  the cached glyphs first, and the faces that point there.
      Glyph_Cache.Drop;
      Fallback.Clear;
      if Read_Data /= Truetype.No_Data then
         Fonts.Free (Read_Data);
      end if;
      Read_Font := UI_Font;
      Read_Face := UI_Face;

      if Face = UI_Face then
         null;
      elsif Face = Fb_Face then
         --  Already loaded as the fallback: it becomes the reading face.
         Read_Font := Fb_Font;
         Read_Data := Fb_Data;
         Read_Face := Face;
         Fb_Data := Truetype.No_Data;
         Fb_Face := 0;
      else
         Fonts.Load (Volume, Faces, Face, New_Font, New_Data, Ok);
         if not Ok and then Fb_Data /= Truetype.No_Data then
            --  Perhaps it did not fit beside the fallback face.
            Fonts.Free (Fb_Data);
            Fb_Face := 0;
            Fonts.Load (Volume, Faces, Face, New_Font, New_Data, Ok);
         end if;
         Log_Font (Face, T0, Ok);
         if Ok then
            Read_Font := New_Font;
            Read_Data := New_Data;
            Read_Face := Face;
         end if;
      end if;
      Prefs.Face := Reading_Settings.Face_Hash (Faces, Read_Face);
      Face_Loaded := True;
      Choose_Fallback;
   end Set_Read_Face;

   --  A screen for when there is no usable font: the 5x7 fallback.
   procedure Show_Problem (Line_1, Line_2 : String)
   with Pre => Display_Ready, Post => Display_Ready
   is
   begin
      Mono_Frame.Clear (Screen);
      Bitmap_Text.Draw (Screen, 24, 360, Line_1, Scale => 3);
      Bitmap_Text.Draw (Screen, 24, 400, Line_2, Scale => 2);
      X4_Display.Show (Screen);
   end Show_Problem;

   procedure Render_Library with Pre => Usable, Post => Usable is
      T0      : Time;
      Battery : Status_Bar.Battery;
   begin
      T0 := Clock;
      Battery := Gauge.Read;
      Library_View.Draw
        (Screen, UI_Font, Books.all, Selected, Battery,
         Heading => (if Folder_Last = 0 then Library_View.Title else Folder (1 .. Folder_Last)));
      Put ("[sxos] library drawn in ");
      Log_Elapsed (T0);
      Put_Line (" ms");
      X4_Display.Show (Screen);
   end Render_Library;

   procedure Set_Folder (Name : String; Pick : String := "")
   with Pre => Usable and then Session_Valid and then Current = Library
               and then not Card_Reader.Is_Open and then Name'Length <= Shelf.Max_Name,
        Post => Usable and then Session_Valid and then Current = Library
                and then not Card_Reader.Is_Open
   is
   begin
      Folder_Last := Name'Length;
      Folder (1 .. Folder_Last) := Name;
      Shelf.Select_Folder (All_Books.all, Name, Books.all);
      Open_Index := 0;
      Selected := (if Books.Count = 0 then 0 else 1);
      for I in 1 .. Books.Count loop
         if Shelf.Name (Books.all, I) = Pick then
            Selected := I;
            exit;
         end if;
      end loop;
   end Set_Folder;

   procedure Leave_Folder
   with Pre => Usable and then Session_Valid and then Current = Library
               and then not Card_Reader.Is_Open,
        Post => Usable and then Session_Valid
   is
      Was : constant String := Folder (1 .. Folder_Last) & "/";
   begin
      Set_Folder ("", Pick => Was);
      Render_Library;
   end Leave_Folder;

   procedure Render_Reader
     (Kind : X4_Display.Refresh_Kind := X4_Display.Fast_Update)
   with
     Pre  => Usable and then Card_Reader.Is_Open,
     Post => Usable and then Card_Reader.Is_Open
   is
      T0      : Time;
      Battery : Status_Bar.Battery;
   begin
      T0 := Clock;
      Battery := Gauge.Read;
      Card_Reader.Draw
        (Volume, Screen,
         Masks.all,
         Prefs.Grey,
         UI_Font,
         Shelf.Title (Books.all, Open_Index),
         Battery,
         Menu => Current = Menu);
      Put ("[reader] chapter");
      Put (Card_Reader.Chapter);
      Put (" page");
      Put (Card_Reader.Page);
      Put ("/");
      Put (Card_Reader.Page_Count);
      Put (" drawn in ");
      Log_Elapsed (T0);
      Put_Line (" ms");
      if Prefs.Grey and then Current /= Menu then
         X4_Display.Show_Grey (Screen, Masks.all, Kind);
      else
         X4_Display.Show (Screen, Kind);
      end if;
   end Render_Reader;

   procedure Render_Contents
   with
     Pre  => Usable and then Card_Reader.Is_Open,
     Post => Usable and then Card_Reader.Is_Open
   is
      T0      : Time;
      Battery : Status_Bar.Battery;
   begin
      T0 := Clock;
      Battery := Gauge.Read;
      Card_Reader.Draw_Contents
        (Screen,
         UI_Font,
         Shelf.Title (Books.all, Open_Index),
         Toc_Selected,
         Toc_Here,
         Battery);
      Put ("[contents] entry");
      Put (Toc_Selected);
      Put (" of");
      Put (Card_Reader.Contents_Count);
      Put (" drawn in ");
      Log_Elapsed (T0);
      Put_Line (" ms");
      X4_Display.Show (Screen);
   end Render_Contents;

   --  From the menu: the table of contents, read on first use.
   procedure Open_Contents
   with
     Pre  =>
       Usable and then Card_Reader.Is_Open and then Card_Reader.Has_Contents,
     Post => Usable and then Session_Valid
   is
      T0 : Time;
   begin
      T0 := Clock;
      Card_Reader.Load_Contents (Volume);
      Toc_Here := Card_Reader.Contents_Here;
      Toc_Selected :=
        (if Toc_Here = 0
         then (if Card_Reader.Contents_Count = 0 then 0 else 1)
         else Toc_Here);
      Put ("[contents]");
      Put (Card_Reader.Contents_Count);
      Put (" entries, reading entry");
      Put (Toc_Here);
      Put (", in ");
      Log_Elapsed (T0);
      Put (" ms, heap free ");
      Log_Heap;
      Put_Line (" KB");
      Current := Contents;
      Render_Contents;
   end Open_Contents;

   procedure Set_Toc_Selection (I : Natural)
   with
     Pre  => Usable and then Session_Valid and then Current = Contents,
     Post => Usable and then Session_Valid
   is
   begin
      if I in 1 .. Card_Reader.Contents_Count and then I /= Toc_Selected then
         Toc_Selected := I;
         Render_Contents;
      end if;
   end Set_Toc_Selection;

   --  Go to entry I and read on from there.
   procedure Go_To_Contents (I : Positive)
   with
     Pre  =>
       Usable
       and then Card_Reader.Is_Open
       and then I <= Card_Reader.Contents_Count,
     Post => Usable and then Session_Valid
   is
      T0    : Time;
      Moved : Boolean;
   begin
      T0 := Clock;
      Card_Reader.Go_To_Entry (Volume, I, Moved);
      Put ("[contents] go to entry");
      Put (I);
      Put (": chapter");
      Put (Card_Reader.Chapter);
      Put (" page");
      Put (Card_Reader.Page);
      Put ("/");
      Put (Card_Reader.Page_Count);
      Put (" in ");
      Log_Elapsed (T0);
      Put_Line (if Moved then " ms" else " ms, but it has no text");
      if Moved then
         Unsaved := True;
         Turned := Clock;
      end if;
      Current := Reading;
      Render_Reader (X4_Display.Clean);
   end Go_To_Contents;

   procedure Set_Selection (I : Natural) with Pre => Usable, Post => Usable is
   begin
      if I in 1 .. Books.Count and then I /= Selected then
         Selected := I;
         Put_Line ("[sxos] selected: " & Shelf.Name (Books.all, Selected));
         Render_Library;
      end if;
   end Set_Selection;

   function Book_Key (I : Shelf.Index) return Store_Record.Key
   is (Store_Record.Book_Key (Shelf.Name (Books.all, I), Books.Books (I).Size))
   with Pre => Data_Valid and then I <= Books.Count;

   --  Record I (0: none) as the book to reopen at boot.
   procedure Remember_Book (I : Natural)
   with Pre => Data_Valid and then I <= Books.Count
   is
      Ok : Boolean;
   begin
      if I = 0 then
         Device_Store.Put (Store_Record.Last_Book_Key, (others => 0), Ok);
      else
         declare
            K : constant Store_Record.Key := Book_Key (I);
         begin
            Device_Store.Put
              (Store_Record.Last_Book_Key, (K.A, K.B, 1, 0), Ok);
         end;
      end if;
      if not Ok then
         Put_Line ("[store] last book NOT saved");
      end if;
   end Remember_Book;

   procedure Save_Position
   with
     Pre  => Data_Valid and then Card_Reader.Is_Open,
     Post => Data_Valid and then not Unsaved
   is
      T0  : Time;
      Pos : constant Card_Reader.Position := Card_Reader.Where;
      Ok  : Boolean;
   begin
      T0 := Clock;
      Device_Store.Put
        (Book_Key (Open_Index),
         (Unsigned_32 (Pos.Chapter), Unsigned_32 (Pos.Offset), 0, 0),
         Ok);
      Unsaved := False;
      Put ("[store] position chapter");
      Put (Pos.Chapter);
      Put (" offset");
      Put (Pos.Offset);
      Put (if Ok then " saved in " else " NOT saved, ");
      Log_Elapsed (T0);
      Put (" ms; generation");
      Put (Device_Store.Generation'Image);
      Put (", slots");
      Put (Device_Store.Used_Slots);
      Put_Line ("");
   end Save_Position;

   procedure Open_Book (I : Shelf.Index)
   with
     Pre  =>
       Usable
       and then Session_Valid
       and then Current = Library
       and then I <= Books.Count,
     Post => Usable and then Session_Valid
   is
      T0      : Time;
      Result  : Card_Books.Status;
      Saved   : Store_Record.Payload;
      Found   : Boolean;
      At_Pos  : Card_Reader.Position;
      Battery : Status_Bar.Battery;
   begin
      T0 := Clock;
      Device_Store.Lookup (Book_Key (I), Saved, Found);
      if Found
        and then Saved (1) <= Unsigned_32 (Natural'Last)
        and then Saved (2) in 1 .. Unsigned_32 (Positive'Last)
      then
         At_Pos :=
           (Chapter => Natural (Saved (1)), Offset => Positive (Saved (2)));
      end if;
      Card_Reader.Open
        (Volume,
         Shelf.Name (Books.all, I),
         Read_Font,
         Prefs.Size,
         At_Pos,
         Result);
      Unsaved := False;
      Put
        ("[reader] open "
         & Shelf.Name (Books.all, I)
         & ": "
         & Result'Image
         & ",");
      Put (Card_Reader.Chapter_Count);
      Put (" chapters, at chapter");
      Put (Card_Reader.Chapter);
      Put (" page");
      Put (Card_Reader.Page);
      Put ("/");
      Put (Card_Reader.Page_Count);
      Put (" in ");
      Log_Elapsed (T0);
      Put (" ms, language """);
      Put (Card_Reader.Language);
      Put (""", heap free ");
      Log_Heap;
      Put_Line (" KB");
      if Result /= Card_Books.OK then
         --  Stay in the Library; the next input redraws it.
         Battery := Gauge.Read;
         Reader_View.Draw_Message
           (Screen,
            UI_Font,
            Shelf.Title (Books.all, I),
            Battery,
            "Cannot open: " & Result'Image);
         X4_Display.Show (Screen);
         return;
      end if;
      Open_Index := I;
      Unsaved := False;
      Remember_Book (I);
      Current := Reading;
      Render_Reader (X4_Display.Clean);
   end Open_Book;

   procedure Close_Book
   with
     Pre  => Usable and then Card_Reader.Is_Open,
     Post => Usable and then Session_Valid
   is
   begin
      Save_Position;
      Card_Reader.Close;
      Remember_Book (0);
      Current := Library;
      Render_Library;
   end Close_Book;

   procedure Render_Settings with Pre => Usable, Post => Usable is
      T0      : Time;
      Battery : Status_Bar.Battery;
   begin
      T0 := Clock;
      Battery := Gauge.Read;
      Settings_View.Draw
        (Screen,
         UI_Font,
         Read_Font,
         Font_Catalog.Display_Name (Faces, Read_Face),
         Prefs.Size,
         Prefs.Grey,
         Battery);
      Put ("[settings] " & Font_Catalog.File_Name (Faces, Read_Face) & ",");
      Put (Prefs.Size);
      Put (" px, drawn in ");
      Log_Elapsed (T0);
      Put_Line (" ms");
      X4_Display.Show (Screen);
   end Render_Settings;

   procedure Open_Settings (From : Mode)
   with
     Pre  =>
       Usable
       and then Session_Valid
       and then From in Library | Reading
       and then Card_Reader.Is_Open = (From = Reading),
     Post => Usable and then Session_Valid
   is
   begin
      if From = Reading then
         Reading_Pos := Card_Reader.Where;
      end if;
      Back_To := From;
      Before := Prefs;
      Face_Loaded := False;
      Current := Settings;
      Render_Settings;
   end Open_Settings;

   --  Before a face change under Settings: close the open book (its
   --  position saved) and drop its hyphenation patterns.  They sit on the
   --  heap after the reading face, so freeing the face alone leaves two
   --  holes, neither large enough for a big face (NanumMyeongjo, 3 MB,
   --  then Noto Sans KR, 4.3 MB, with 6 MB free: the load failed).
   procedure Make_Room
   with
     Pre  => Usable and then Session_Valid and then Current = Settings,
     Post => Usable and then not Card_Reader.Is_Open and then not Unsaved
   is
   begin
      if Card_Reader.Is_Open then
         if Unsaved then
            Save_Position;
         end if;
         Card_Reader.Close;
         Card_Hyphens.Release;
      end if;
   end Make_Room;

   --  The next face in direction Step that loads.
   procedure Step_Face (Step : Integer)
   with
     Pre  => Usable and then Session_Valid and then Current = Settings,
     Post => Usable and then not Unsaved and then not Card_Reader.Is_Open
   is
      I  : Font_Catalog.Index := Read_Face;
      Ok : Boolean;
   begin
      Make_Room;
      for K in 1 .. Faces.Count - 1 loop
         pragma Loop_Invariant (Usable and then not Unsaved);
         pragma Loop_Invariant (I <= Faces.Count);
         if Step > 0 then
            I := (if I >= Faces.Count then 1 else I + 1);
         else
            I := (if I <= 1 then Faces.Count else I - 1);
         end if;
         Set_Read_Face (I, Ok);
         exit when Ok;
      end loop;
   end Step_Face;

   procedure Save_Settings with Pre => Usable is
      Ok : Boolean;
   begin
      Device_Store.Put
        (Store_Record.Settings_Key, Reading_Settings.To_Payload (Prefs), Ok);
      Put ("[store] settings");
      Put (Prefs.Size);
      Put_Line
        (" px, "
         & Font_Catalog.File_Name (Faces, Read_Face)
         & (if Ok then "" else ": NOT saved"));
   end Save_Settings;

   --  Leave Settings for the screen it was opened from.  An open book is
   --  laid out again, at its position, when its face or size changed.
   procedure Close_Settings
   with
     Pre  => Usable and then Session_Valid and then Current = Settings,
     Post => Usable and then Session_Valid
   is
      use type Reading_Settings.Values;
      T0     : Time;
      Pos    : Card_Reader.Position;
      Result : Card_Books.Status;
   begin
      T0 := Clock;
      if Prefs /= Before then
         Save_Settings;
      end if;
      if Back_To /= Reading then
         Current := Library;
         Render_Library;
         return;
      end if;
      if not Face_Loaded
        and then Prefs.Size = Before.Size
        and then Card_Reader.Is_Open
      then
         Current := Reading;
         Render_Reader;
         return;
      end if;
      Pos := Reading_Pos;
      Card_Reader.Open
        (Volume,
         Shelf.Name (Books.all, Open_Index),
         Read_Font,
         Prefs.Size,
         Pos,
         Result);
      Put ("[reader] relaid out: " & Result'Image & ", chapter");
      Put (Card_Reader.Chapter);
      Put (" page");
      Put (Card_Reader.Page);
      Put ("/");
      Put (Card_Reader.Page_Count);
      Put (" in ");
      Log_Elapsed (T0);
      Put_Line (" ms");
      if Result /= Card_Books.OK then
         --  The failed reopen closed the reading session. There is no live
         --  position for the delayed-save path to write.
         Unsaved := False;
         Remember_Book (0);
         Current := Library;
         Render_Library;
         return;
      end if;
      Current := Reading;
      Render_Reader (X4_Display.Clean);
   end Close_Settings;

   procedure On_Settings (A : Settings_View.Action)
   with
     Pre  => Usable and then Session_Valid and then Current = Settings,
     Post => Usable and then Session_Valid
   is
   begin
      case A is
         when Settings_View.None         =>
            return;

         when Settings_View.Prev_Face    =>
            Step_Face (-1);

         when Settings_View.Next_Face    =>
            Step_Face (1);

         when Settings_View.Smaller      =>
            Prefs.Size := Reading_Settings.Smaller (Prefs.Size);

         when Settings_View.Larger       =>
            Prefs.Size := Reading_Settings.Larger (Prefs.Size);

         when Settings_View.Switch_Style =>
            Prefs.Grey := not Prefs.Grey;

         when Settings_View.Done         =>
            Close_Settings;
            return;
      end case;
      Render_Settings;
   end On_Settings;

   procedure Turn (Step : Integer)
   with
     Pre  => Usable and then Card_Reader.Is_Open,
     Post => Usable and then Card_Reader.Is_Open
   is
      T0    : Time;
      Moved : Boolean;
   begin
      T0 := Clock;
      if Step > 0 then
         Card_Reader.Next_Page (Volume, Moved);
      else
         Card_Reader.Prev_Page (Volume, Moved);
      end if;
      Put ("[reader] turn in ");
      Log_Elapsed (T0);
      Put_Line (if Moved then " ms" else " ms: end of the book");
      if Moved then
         Render_Reader;
         Unsaved := True;
         Turned := Clock;
      end if;
   end Turn;

   --  Show the sleep screen, save the open book's position, and
   --  deep-sleep until the power button is pressed.  Off: the off screen,
   --  and only a long press turns the reader on.  Either way the open book
   --  is reopened at the next boot (Last_Book_Key).
   procedure Go_To_Sleep (Why : String; Off : Boolean := False)
   with Pre => Usable, No_Return, Always_Terminates => False
   is
      use type Reading_Settings.Values;
      Book_Open : constant Boolean := Card_Reader.Is_Open;
      Battery   : Status_Bar.Battery;
   begin
      Put
        (if Off then "[power] turning off: " else "[power] going to sleep: ");
      Put_Line (Why);
      if Current = Settings and then Prefs /= Before then
         Save_Settings;
      end if;
      if Book_Open then
         Save_Position;
      end if;
      Battery := Gauge.Read;
      Sleep_View.Draw
        (Screen,
         UI_Font,
         (if Book_Open
          then Shelf.Title (Books.all, Open_Index)
          else Library_View.Title),
         Battery,
         Off);
      pragma
        Warnings
          (GNATprove,
           Off,
           "*x4_display.old_valid*not used*",
           Reason =>
             "The final sleep image is not reused after panel shutdown.");
      X4_Display.Show (Screen, X4_Display.Clean);
      pragma Warnings (GNATprove, On, "*x4_display.old_valid*not used*");
      X4_Display.Sleep;
      Power.Sleep (Off);
   end Go_To_Sleep;

   procedure On_Button (Step : Integer)
   with
     Pre  => Usable and then Session_Valid,
     Post => Usable and then Session_Valid
   is
   begin
      case Current is
         when Library  =>
            if Step > 0 and then Selected < Books.Count then
               Set_Selection (Selected + 1);
            elsif Step < 0 and then Selected > 1 then
               Set_Selection (Selected - 1);
            end if;

         when Reading  =>
            Turn (Step);

         when Menu     =>
            Current := Reading;
            Render_Reader;

         when Contents =>
            if Step > 0 and then Toc_Selected < Card_Reader.Contents_Count then
               Set_Toc_Selection (Toc_Selected + 1);
            elsif Step < 0 and then Toc_Selected > 1 then
               Set_Toc_Selection (Toc_Selected - 1);
            end if;

         when Settings =>
            On_Settings
              (if Step > 0
               then Settings_View.Larger
               else Settings_View.Smaller);
      end case;
   end On_Button;

   procedure On_Tap (X, Y : Natural)
   with
     Pre  => Usable and then Session_Valid,
     Post => Usable and then Session_Valid
   is
      Hit : Natural;
   begin
      case Current is
         when Library  =>
            if Library_View.Settings_At (X, Y) then
               Open_Settings (Library);
               return;
            end if;
            if Library_View.Page_Step_At (X, Y) /= 0 then
               Set_Selection
                 (Library_View.Page_Target
                    (UI_Font,
                     Books.all,
                     Selected,
                     Library_View.Page_Step_At (X, Y)));
               return;
            end if;
            Hit := Library_View.Book_At (UI_Font, Books.all, Selected, Y);
            if Hit /= 0 and then Hit = Selected then
               if Shelf.Is_Up (Books.all, Hit) then
                  Leave_Folder;
               elsif Shelf.Is_Folder (Books.all, Hit) then
                  Set_Folder (Shelf.Title (Books.all, Hit));
                  Render_Library;
               else
                  Open_Book (Hit);
               end if;
            else
               Set_Selection (Hit);
            end if;

         when Reading  =>
            case Reader_View.Zone_At (X, Y) is
               when Reader_View.Menu    =>
                  Current := Menu;
                  Render_Reader;

               when Reader_View.Back    =>
                  Turn (-1);

               when Reader_View.Forward =>
                  Turn (1);
            end case;

         when Menu     =>
            case Reader_View.Menu_At (X, Y, Card_Reader.Has_Contents) is
               when Reader_View.Library  =>
                  Close_Book;

               when Reader_View.Contents =>
                  if Card_Reader.Has_Contents then
                     Open_Contents;
                  end if;

               when Reader_View.Settings =>
                  Open_Settings (Reading);

               when Reader_View.Close    =>
                  Current := Reading;
                  Render_Reader;
            end case;

         when Contents =>
            if Toc_View.Back_At (X, Y) then
               Current := Reading;
               Render_Reader;
            elsif Toc_View.Page_Step_At (X, Y) /= 0 then
               Set_Toc_Selection
                 (Toc_View.Page_Target
                    (UI_Font,
                     Card_Reader.Contents_Count,
                     Toc_Selected,
                     Toc_View.Page_Step_At (X, Y)));
            else
               Hit :=
                 Toc_View.Entry_At
                   (UI_Font, Card_Reader.Contents_Count, Toc_Selected, Y);
               if Hit /= 0 and then Hit = Toc_Selected then
                  Go_To_Contents (Hit);
               else
                  Set_Toc_Selection (Hit);
               end if;
            end if;

         when Settings =>
            On_Settings (Settings_View.Action_At (X, Y));
      end case;
   end On_Tap;

   --  The Home key: back to the Library from anywhere, closing the open
   --  book as the menu's Library button does.  Settings are saved first;
   --  a face change there may already have closed the book (Make_Room).
   procedure On_Home
   with
     Pre  => Usable and then Session_Valid,
     Post => Usable and then Session_Valid
   is
      use type Reading_Settings.Values;
   begin
      Put_Line ("[input] home key in " & Current'Image);
      if Current = Settings and then Prefs /= Before then
         Save_Settings;
      end if;
      if Card_Reader.Is_Open then
         Close_Book;
      elsif Current = Library and then Folder_Last > 0 then
         Leave_Folder;
      elsif Current /= Library then
         Remember_Book (0);
         Current := Library;
         Render_Library;
      end if;
   end On_Home;

   --  Debounce one button at level Raw (True: pressed); Pressed_Now is set on
   --  the press edge.
   procedure Debounce
     (State : in out Button_State; Raw : Boolean; Pressed_Now : out Boolean) is
   begin
      Pressed_Now := False;
      if Raw = State.Pressed then
         State.Ticks := 0;
      else
         if State.Ticks = 2 then
            --  60 ms of a stable new level
            State.Pressed := Raw;
            State.Ticks := 0;
            Pressed_Now := Raw;
         else
            State.Ticks := State.Ticks + 1;
         end if;
      end if;
   end Debounce;

   procedure Scan_Button
     (State : in out Button_State; Pin : Application_IO.Button; Step : Integer)
   with
     Pre  => Usable and then Session_Valid,
     Post => Usable and then Session_Valid
   is
      Raw : Boolean;
      Now : Boolean;
   begin
      Raw := Application_IO.Down (Pin);  --  active-low
      Debounce (State, Raw, Now);
      if Now then
         Last_Input := Clock;
         On_Button (Step);
      end if;
   end Scan_Button;

   procedure Initialize (Success : out Boolean) is
      Status      : FS.Mount_Status;
      Scan_Result : Scan.Scan_Status;
      Card_Ok     : Boolean;
      Store_Ok    : Boolean;
      T_Store     : Time;
   begin
      Power.Initialize;
      Power_Key.Pressed := Power.Button_Down;  --  still held from the wake
      Power_IO.Pause (200);
      Put_Line ("[sxos] bare-metal Ada Xteink X4 Pro reader");
      --  Display, SD card and touch all share the board peripheral rail, which
      --  X4_Display.Initialize raises.  The gauge shares the touch I2C bus.
      X4_Display.Initialize;
      if Power.Turning_On then
         Lockup.Splash (Screen);
         X4_Display.Show (Screen, X4_Display.Full);
      end if;
      X4_Touch.Initialize (Touch_OK);
      Gauge.Initialize;

      Put ("[store] ROM flash size ");
      Put (Integer (Int_Flash.Rom_Chip_Size / 1024));
      Put_Line (" KB");
      T_Store := Clock;
      Device_Store.Mount (Store_Ok);
      Put ("[store] mount: " & (if Store_Ok then "OK" else "FAILED") & ",");
      Put (Device_Store.Entries);
      Put (" entries, generation");
      Put (Device_Store.Generation'Image);
      Put (", slots");
      Put (Device_Store.Used_Slots);
      Put (", in ");
      Log_Elapsed (T_Store);
      Put_Line (" ms");

      Card.Initialize (Card_Ok);
      if not Card_Ok then
         Show_Problem ("No SD card", "Insert a FAT32 card and restart.");
         Success := False;
         return;
      end if;

      FS.Mount (Volume, Status);
      Put_Line ("[card] mount: " & Status'Image);
      if Status /= FS.OK then
         Show_Problem ("Card not readable", "Mount: " & Status'Image);
         Success := False;
         return;
      end if;

      Scan.Scan_Fonts (Volume, Faces, Scan_Result);
      Put ("[card] fonts: " & Scan_Result'Image & ",");
      Put (Integer (Faces.Count));
      Put_Line (" regular faces");
      for I in 1 .. Faces.Count loop
         Put_Line ("[card]   " & Font_Catalog.File_Name (Faces, I));
      end loop;
      if Font_Catalog.Default (Faces) /= 0 then
         Load_UI_Font (Font_Catalog.Default (Faces));
      end if;
      if not Have_Font then
         Show_Problem ("No usable font", "Put a TrueType .ttf into /Fonts.");
         Success := False;
         return;
      end if;

      --  The face for code blocks (a monospaced one in /Fonts/Code), loaded
      --  once; without it, code is set in the reading face.
      declare
         Code_Faces : Font_Catalog.List;
         Code_Font  : Truetype.Font;
         Code_Ok    : Boolean;
         Code_Scan  : Scan.Scan_Status;
      begin
         Scan.Scan_Code_Fonts (Volume, Code_Faces, Code_Scan);
         if Font_Catalog.Default (Code_Faces) /= 0 then
            Code_Fonts.Load
              (Volume, Code_Faces, Font_Catalog.Default (Code_Faces),
               Code_Font, Code_Ok);
            if Code_Ok then
               Card_Reader.Set_Code_Face (Code_Font);
            end if;
            Put_Line ("[card] code face: "
                      & Font_Catalog.File_Name
                          (Code_Faces, Font_Catalog.Default (Code_Faces))
                      & (if Code_Ok then "" else " (NOT loaded)"));
         else
            Put_Line ("[card] no code face in /"
                      & Scan.Code_Fonts_Folder & ": " & Code_Scan'Image);
         end if;
      end;

      declare
         Saved : Store_Record.Payload;
         Found : Boolean;
         Face  : Font_Catalog.Count_Type;
         pragma
           Warnings
             (GNATprove,
              Off,
              "*Ok*not used*",
              Reason =>
                "Set_Read_Face logs failure and retains the interface font.");
         Ok    : Boolean;
      begin
         Device_Store.Lookup (Store_Record.Settings_Key, Saved, Found);
         if Found then
            Prefs := Reading_Settings.From_Payload (Saved);
            Face := Reading_Settings.Find_Face (Faces, Prefs.Face);
            if Face /= 0 then
               Set_Read_Face (Face, Ok);
            end if;
         end if;
         Prefs.Face := Reading_Settings.Face_Hash (Faces, Read_Face);
         if Fallback.Count = 0 then
            Choose_Fallback;   --  the default reading face: not chosen yet

         end if;
         Put ("[settings] " & (if Found then "saved" else "defaults") & ":");
         Put (Prefs.Size);
         Put_Line (" px, " & Font_Catalog.File_Name (Faces, Read_Face));
      end;

      Scan.Scan_Books (Volume, All_Books.all, Scan_Result);
      Put ("[card] books: " & Scan_Result'Image & ",");
      Put (Integer (All_Books.Count));
      Put_Line (" found");
      Set_Folder ("");

      Application_IO.Configure_Buttons;

      --  Go back into the book that was open, unless the last boot's attempt
      --  to do so never finished: then forget it, so the reader cannot get
      --  stuck resetting on a book that crashes it.
      declare
         use type Store_Record.Key;
         Safe  : Boolean;
         Last  : Store_Record.Payload;
         Found : Boolean;
      begin
         Device_Store.Lookup (Store_Record.Last_Book_Key, Last, Found);
         if Found and then Last (3) = 1 then
            Safe := Power.Resume_Safe;
            if Safe then
               Power.Begin_Resume;
               for I in 1 .. All_Books.Count loop
                  pragma
                    Loop_Invariant
                      (Usable
                       and then Session_Valid
                       and then Current = Library);
                  if not Shelf.Is_Folder (All_Books.all, I)
                    and then Store_Record.Book_Key
                      (Shelf.Name (All_Books.all, I), All_Books.Books (I).Size)
                      = (Store_Record.Position, Last (1), Last (2))
                  then
                     declare
                        Name : constant String := Shelf.Name (All_Books.all, I);
                     begin
                        Set_Folder (Shelf.Folder_Of (All_Books.all, I), Pick => Name);
                        if Selected > 0 and then Shelf.Name (Books.all, Selected) = Name then
                           Open_Book (Selected);
                        end if;
                     end;
                     exit;
                  end if;
               end loop;
            else
               Put_Line
                 ("[sxos] last boot did not finish reopening its book;"
                  & " starting in the Library");
               Remember_Book (0);
            end if;
         end if;
         Power.End_Resume;
      end;
      if Current = Library then
         Render_Library;
         Put_Line ("[sxos] library shown; awaiting input");
      end if;
      Last_Input := Clock;

      Started := True;
      Success := True;
   end Initialize;

   procedure Poll is
      Sample : Time;
   begin
      Scan_Button (Left, Left_Pin, -1);
      Scan_Button (Right, Right_Pin, 1);
      declare
         Now, Raw : Boolean;
      begin
         Raw := Power.Button_Down;
         Debounce (Power_Key, Raw, Now);
         Sample := Clock;
         if Now then
            Last_Input := Clock;
            Power_Pending := True;
            Power_Down := Clock;
         elsif Power_Pending and then not Power_Key.Pressed then
            Go_To_Sleep ("power button");
         elsif Power_Pending and then Sample - Power_Down >= Power_Off_Hold
         then
            Go_To_Sleep ("power button held", Off => True);
         end if;
      end;
      Sample := Clock;
      if Sample - Last_Input > Idle_Limit then
         Go_To_Sleep ("idle");
      end if;

      Sample := Clock;
      if Unsaved
        and then Current /= Library
        and then Sample - Turned > Save_Delay
      then
         Save_Position;
      end if;

      declare
         TX, TY  : Natural;
         Contact : Boolean;
         Home    : Boolean;
      begin
         X4_Touch.Read_Contact (TX, TY, Contact, Home);
         if Home then
            Last_Input := Clock;
            On_Home;
         elsif Contact then
            Last_Input := Clock;
            On_Tap (TX, TY);
         end if;
      end;
   end Poll;

   function Current_Mode return Mode
   is (Current);
   function Selected_Book return Natural
   is (Selected);
   function Book_Count return Natural
   is (Books.Count);
end Application;
