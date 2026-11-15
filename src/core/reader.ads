with Book_Source;
with Fat32;
with Hyphen_Loader;
with Mono_Frame;
with Status_Bar;
with Truetype;

--  A reading session: the open book, its current chapter laid out into
--  pages, and the page on the screen.
--
--  Page turns run across chapter boundaries; chapters with no text (a
--  cover image, an empty title page) are skipped.  A chapter that fails to
--  load is one page with the reason on it, so the rest of the book stays
--  reachable.  The position is (chapter, byte offset of the page start):
--  it survives re-laying out the chapter at another size.
--
--  Chapters are hyphenated in their language: the one Language_Guess finds
--  in the chapter's text when it is sure, else the book's metadata, else
--  the last chapter's.  Metadata is often wrong (a German book tagged
--  "en"), which is why the text comes first.
--
--  One session at a time: the state is the package's own, and the page
--  table is on the heap.  Instantiate at library level, not inside a
--  subprogram, to keep that state off the stack.
generic
   with package FS is new Fat32 (<>);
   with package Books is new Book_Source (FS => FS, others => <>);
   with package Hyphens is new Hyphen_Loader (FS => FS, others => <>);
package Reader
  with SPARK_Mode => On, Abstract_State => State,
       Initializes => State, Initial_Condition => Consistent and then not Is_Open
is
   use type Books.Status;

   --  Internal session invariant, available to verified callers.
   function Consistent return Boolean with Ghost, Global => State;


   type Position is record
      Chapter : Natural := 0;    --  0: the start of the book
      Offset  : Positive := 1;   --  byte in that chapter's text
   end record;

   --  Pages per chapter; the last one runs to the end of a longer chapter.
   Max_Pages : constant := 16_384;

   --  Open Name at At_Pos (or the book's first page), laid out in F at
   --  Size (clamped to the layout engine's supported maximum). On failure
   --  nothing is open.
   procedure Open
     (V      : in out FS.Volume;
      Name   : String;
      F      : Truetype.Font;
      Size   : Positive;
      At_Pos : Position;
      Result : out Books.Status)
     with Pre => Consistent,
          Post => Consistent and then Is_Open = (Result = Books.OK);

   procedure Close
     with Pre => Consistent,
          Post => Consistent and then not Is_Open and then Chapter = 0
                  and then Page = 0 and then Page_Count = 0;

   --  Set code blocks in C (a monospaced face), for the books opened from
   --  now on; without a call, they are set in the reading face.
   procedure Set_Code_Face (C : Truetype.Font)
     with Global => (In_Out => State),
          Pre => Consistent, Post => Consistent and (Is_Open = Is_Open'Old);

   function Is_Open return Boolean with Pre => Consistent;

   --  Turn the page; Moved is False at either end of the book.
   procedure Next_Page (V : in out FS.Volume; Moved : out Boolean)
     with Pre => Consistent and then Is_Open, Post => Consistent and then Is_Open;
   procedure Prev_Page (V : in out FS.Volume; Moved : out Boolean)
     with Pre => Consistent and then Is_Open, Post => Consistent and then Is_Open;

   function Where return Position
     with Pre => Consistent and then Is_Open;

   --  The current chapter's language tag ("" if unknown).
   function Language return String with Pre => Consistent;

   function Chapter return Natural with Pre => Consistent;
   function Chapter_Count return Natural with Pre => Consistent;
   function Page return Natural with Pre => Consistent;
   function Page_Count return Natural with Pre => Consistent;

   --  The table of contents (Book_Source.Load_Contents): EPUBs only.
   function Has_Contents return Boolean with Pre => Consistent;
   procedure Load_Contents (V : in out FS.Volume)
     with Pre => Consistent and then Is_Open and then Has_Contents,
          Post => Consistent and then Is_Open;
   function Contents_Count return Natural with Pre => Consistent;
   procedure Draw_Contents
     (Fr : out Mono_Frame.Frame; F : Truetype.Font; Title : String;
      Selected, Here : Natural; Batt : Status_Bar.Battery)
     with Pre => Consistent and then Is_Open
                 and then Title'Last < Positive'Last - 3,
          Post => Consistent and then Is_Open;

   --  The entry the current page belongs to: the last one, in the order
   --  of the book, that starts on this page or before it (0 if none).
   --  Anchors in chapters other than the current one are taken to be at
   --  their chapter's start.
   function Contents_Here return Natural
     with Pre => Consistent and then Is_Open,
          Post => Contents_Here'Result <= Contents_Count;

   --  Go to the page where entry I starts (the next chapter with text, if
   --  its chapter has none).  Moved is False, and the position unchanged,
   --  when there is no such page. If restoring the old chapter fails to
   --  read, show its error screen instead.
   procedure Go_To_Entry
     (V : in out FS.Volume; I : Positive; Moved : out Boolean)
     with Pre => Consistent and then Is_Open and then I <= Contents_Count,
          Post => Consistent and then Is_Open;

   --  The current page, with Title in the status bar, and the menu over it
   --  when Menu is set.  Everything but the book's text is in UI.  With
   --  Grey, the text is anti-aliased, its grey pixels marked in Masks (see
   --  Reader_View.Draw_Page); not under the menu, which is black and white.
   --  The page's images are read from the book as it is drawn (Image_Draw);
   --  one that cannot be read is an empty frame.
   procedure Draw
     (V     : in out FS.Volume;
      Fr    : out Mono_Frame.Frame;
      Masks : out Mono_Frame.Grey_Masks;
      Grey  : Boolean;
      UI    : Truetype.Font;
      Title : String;
      Batt  : Status_Bar.Battery;
      Menu  : Boolean := False)
     with Pre => Consistent and then Is_Open and then Title'Last < Positive'Last - 3, Post => Consistent and then Is_Open;

end Reader;
