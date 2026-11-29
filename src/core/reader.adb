with Image_Draw;
with Toc;
with Toc_View;
with Language_Guess;
with Page_Layout;
with Reader_View;
with Text_Metrics;

package body Reader
  with SPARK_Mode => On,
       Refined_State => (State => (Starts, Work, Book, Opened, Font, Code_Font, Has_Code, Metrics,
                                  Geo, Current, Loaded, Pages, Shown,
                                  Meta_Tag, Meta_Last, Lang_Tag, Lang_Last))
is
   use type Books.Status;

   type Offset_Array_Access is access Page_Layout.Offset_Array;

   Starts : Offset_Array_Access :=
     new Page_Layout.Offset_Array'(1 .. Max_Pages => 1);

   --  Page_Layout's workspace: large, so on the heap.
   type Workspace_Access is access Page_Layout.Workspace;
   Work : Workspace_Access := new Page_Layout.Workspace;

   Book    : Books.Book;
   Opened  : Boolean := False;
   Font    : Truetype.Font;
   Code_Font : Truetype.Font;
   Has_Code  : Boolean := False;
   --  On the heap: the kerning tables make it large.
   type Metrics_Access is access Text_Metrics.Table;
   Metrics : Metrics_Access := new Text_Metrics.Table;
   Geo     : Page_Layout.Geometry;

   Current : Natural := 0;             --  chapter
   Loaded  : Books.Status := Books.OK; --  how loading it went
   Pages   : Natural range 0 .. Max_Pages := 0;             --  0: no text, or it failed
   Shown   : Natural range 0 .. Max_Pages := 0;             --  page

   --  The book's language from its metadata, and the current chapter's.
   Max_Tag   : constant := 35;
   Meta_Tag  : String (1 .. Max_Tag) := (others => ' ');
   Meta_Last : Natural range 0 .. Max_Tag := 0;
   Lang_Tag  : String (1 .. Max_Tag) := (others => ' ');
   Lang_Last : Natural range 0 .. Max_Tag := 0;

   function Text_Last return Natural is (Books.Text_Last (Book));

   function Consistent return Boolean is
     (Starts /= null and then Starts'First = 1 and then Starts'Last = Max_Pages
      and then Work /= null and then Metrics /= null
      and then (if Current > 0 then
                  Text_Metrics.Size (Metrics.all) <= Page_Layout.Max_Size)
      and then Current <= Books.Chapter_Count (Book)
      and then (if Current = 0 then Pages = 0 and then Shown = 0
                else Shown in 1 .. Natural'Max (1, Pages))
      and then (if Opened then Current > 0)
      and then Page_Layout.Ordered_Starts (Starts.all, Pages)
      and then (if Pages > 0 then Text_Last > 0
                and then (for all I in 1 .. Pages => Starts (I) <= Text_Last)));

   procedure Set_Language (Tag : String)
     with Post => Lang_Last <= Max_Tag
   is
      N : constant Natural := Natural'Min (Tag'Length, Max_Tag);
   begin
      Lang_Tag (1 .. N) := Tag (Tag'First .. Tag'First + (N - 1));
      Lang_Last := N;
   end Set_Language;

   --  Pick the language of the chapter just loaded (see the spec) and its
   --  patterns.
   procedure Choose_Language (V : in out FS.Volume)
     with Pre => Consistent and then Text_Last > 0,
          Post => Consistent
   is
      use type Language_Guess.Language;
      G    : constant Language_Guess.Language :=
        Language_Guess.Guess (Books.Text (Book) (1 .. Text_Last));
      Code : constant String := Language_Guess.Code (G);
      Meta : constant String := Meta_Tag (1 .. Meta_Last);
   begin
      if G /= Language_Guess.Unknown then
         --  Keep the metadata's region ("en-GB") when it agrees.
         if Meta_Last >= 2 and then Meta (1 .. 2) = Code
           and then (Meta_Last = 2 or else Meta (3) in '-' | '_')
         then
            Set_Language (Meta);
         else
            Set_Language (Code);
         end if;
      end if;
      Hyphens.Select_Language (V, Lang_Tag (1 .. Lang_Last), Geo.Hyph);
   end Choose_Language;

   --  Load chapter C and lay it out.
   procedure Load (V : in out FS.Volume; C : Positive)
     with Pre => Consistent and then C <= Books.Chapter_Count (Book)
                  and then Text_Metrics.Size (Metrics.all) <= Page_Layout.Max_Size,
          Post => Books.Chapter_Count (Book) = Books.Chapter_Count (Book)'Old
                  and then Consistent and then Current = C and then Shown = 1
                  and then Opened = Opened'Old
   is
      pragma Warnings (GNATprove, Off, "*Complete*not used*",
                       Reason => "A full page table deliberately truncates the chapter.");
      Complete : Boolean;
   begin
      Books.Load (V, Book, C, Loaded);
      Current := C;
      Pages := 0;
      Shown := 1;
      if Loaded = Books.OK and then Text_Last > 0 then
         Choose_Language (V);
         Page_Layout.Paginate
           (Metrics.all, Font, Geo, Books.Text (Book) (1 .. Text_Last),
            Work.all, Starts.all, Pages, Complete);
      end if;
   end Load;

   --  Something to show: text, or the reason there is none.
   function Showable return Boolean is
     (Pages > 0 or else Loaded /= Books.OK);

   --  From chapter C on, in direction Step, load the first showable
   --  chapter.  Found is False, with Current's contents undefined, when
   --  there is none.
   procedure Seek
     (V : in out FS.Volume; C : Positive; Step : Integer; Found : out Boolean)
     with Pre => Consistent and then Step in -1 | 1
                  and then Text_Metrics.Size (Metrics.all) <= Page_Layout.Max_Size,
          Post => Books.Chapter_Count (Book) = Books.Chapter_Count (Book)'Old
                  and then Consistent
                  and then Opened = Opened'Old
                  and then (if Found then Current > 0)
   is
      I : Integer := C;
   begin
      Found := False;
      while I in 1 .. Books.Chapter_Count (Book) loop
         pragma Loop_Invariant (Consistent);
         pragma Loop_Invariant (Text_Metrics.Size (Metrics.all) <= Page_Layout.Max_Size);
         pragma Loop_Invariant
           (Books.Chapter_Count (Book) = Books.Chapter_Count (Book)'Loop_Entry);
         pragma Loop_Invariant (Opened = Opened'Loop_Entry);
         pragma Loop_Variant (Decreases => (if Step = 1 then
           Books.Chapter_Count (Book) - I else I));
         Load (V, I);
         if Showable then
            Found := True;
            return;
         end if;
         I := I + Step;
      end loop;
   end Seek;

   procedure Open
     (V      : in out FS.Volume;
      Name   : String;
      F      : Truetype.Font;
      Size   : Positive;
      At_Pos : Position;
      Result : out Books.Status)
   is
      Found : Boolean;
   begin
      Close;
      Books.Open (V, Name, Book, Result);
      if Result /= Books.OK then
         return;
      end if;
      if Books.Chapter_Count (Book) = 0 then
         Books.Close (Book);
         Result := Books.Not_A_Book;
         return;
      end if;
      Books.Language (Book, Meta_Tag, Meta_Last);
      Set_Language (Meta_Tag (1 .. Meta_Last));
      Font := F;
      Text_Metrics.Prepare (Metrics.all, F, Positive'Min (Size, Page_Layout.Max_Size));
      Geo := Page_Layout.Make
        (Metrics.all, F, Reader_View.Col_Width, Reader_View.Area_Height);
      if Has_Code then
         Page_Layout.Use_Code_Face (Geo, Code_Font);
      end if;

      if At_Pos.Chapter in 1 .. Books.Chapter_Count (Book) then
         Seek (V, At_Pos.Chapter, 1, Found);
         if Found and then Current = At_Pos.Chapter and then Pages > 0 then
            Shown := Page_Layout.Page_Of (Starts.all, Pages, At_Pos.Offset);
         end if;
      else
         Seek (V, 1, 1, Found);
      end if;
      if not Found then
         --  No chapter has any text: show the first one's emptiness.
         Load (V, 1);
      end if;
      Opened := True;
   end Open;

   procedure Close is
   begin
      Books.Close (Book);
      Opened := False;
      Current := 0;
      Pages := 0;
      Shown := 0;
   end Close;

   function Is_Open return Boolean is (Opened);

   procedure Set_Code_Face (C : Truetype.Font)
     with Refined_Global =>
       (Output => (Code_Font, Has_Code),
        Proof_In => (Starts, Work, Metrics, Current, Book, Pages, Shown, Opened))
   is
   begin
      Code_Font := C;
      Has_Code := True;
   end Set_Code_Face;

   procedure Next_Page (V : in out FS.Volume; Moved : out Boolean) is
      Was_Chapter : constant Natural := Current;
      Was_Page    : constant Natural := Shown;
   begin
      Moved := True;
      if Shown < Pages then
         Shown := Shown + 1;
         return;
      end if;
      if Current < Books.Chapter_Count (Book) then
         Seek (V, Current + 1, 1, Moved);
      else
         Moved := False;
      end if;
      if not Moved and then Current /= Was_Chapter then
         Load (V, Was_Chapter);
         Shown := Natural'Max (Shown, Natural'Min (Was_Page, Pages));
      end if;
   end Next_Page;

   procedure Prev_Page (V : in out FS.Volume; Moved : out Boolean) is
      Was_Chapter : constant Natural := Current;
      Was_Page    : constant Natural := Shown;
   begin
      Moved := True;
      if Shown > 1 then
         Shown := Shown - 1;
         return;
      end if;
      if Current > 1 then
         Seek (V, Current - 1, -1, Moved);
      else
         Moved := False;
      end if;
      if Moved then
         Shown := Natural'Max (1, Pages);
      elsif Current /= Was_Chapter then
         Load (V, Was_Chapter);
         Shown := Natural'Max (Shown, Natural'Min (Was_Page, Pages));
      end if;
   end Prev_Page;

   function Where return Position is
     ((Chapter => Current,
       Offset  => (if Pages > 0 then Starts (Shown) else 1)));

   function Language return String is (Lang_Tag (1 .. Lang_Last));
   function Chapter return Natural is (Current);
   function Chapter_Count return Natural is
     (if Opened then Books.Chapter_Count (Book) else 0);
   function Page return Natural is (Shown);
   function Page_Count return Natural is (Pages);

   function Has_Contents return Boolean is
     (Opened and then Books.Has_Contents (Book));

   procedure Load_Contents (V : in out FS.Volume) is
   begin
      Books.Load_Contents (V, Book);
   end Load_Contents;

   function Contents_Count return Natural is
     (if Opened then Books.Contents_Count (Book) else 0);
   procedure Draw_Contents
     (Fr : out Mono_Frame.Frame; F : Truetype.Font; Title : String;
      Selected, Here : Natural; Batt : Status_Bar.Battery)
   is
      Lines : constant access constant Toc.Line_Array := Books.Contents_Lines (Book);
      Labels : constant access constant String := Books.Contents_Labels (Book);
      Count : constant Natural := Books.Contents_Count (Book);
   begin
      if Lines /= null and then Labels /= null
        and then Labels'Last < Positive'Last - 3
        and then (for all I in 1 .. Count =>
                    Lines (I).Last < Lines (I).First
                    or else (Lines (I).First >= Labels'First
                             and then Lines (I).Last <= Labels'Last))
      then
         Toc_View.Draw (Fr, F, Title, Labels.all, Lines (1 .. Count),
                        Selected, Here, Batt);
      else
         Toc_View.Draw (Fr, F, Title, "", (1 .. 0 => <>), Selected, Here, Batt);
      end if;
   end Draw_Contents;

   --  Where entry I's target is in the current chapter's text: its
   --  anchor, or the start.
   function Entry_Offset (T : Books.Target) return Positive is
      O : constant Natural :=
        (if T.Has_Anchor then Books.Anchor_Offset (Book, T.Anchor) else 0);
   begin
      return (if O = 0 then 1 else O);
   end Entry_Offset;

   function Contents_Here return Natural is
      --  The page ends before the next one's start (or the text's end).
      Page_End : constant Positive :=
        (if Pages > 0 and then Shown < Pages then Starts (Shown + 1)
         else Text_Last + 1);
      Best     : Natural := 0;
      Best_Ch  : Natural := 0;
      Best_Off : Positive := 1;
   begin
      for I in 1 .. Contents_Count loop
         pragma Loop_Invariant (Best <= Contents_Count);
         declare
            T   : constant Books.Target := Books.Contents_Target (Book, I);
            Off : Positive := 1;
         begin
            if T.Chapter = Current then
               Off := Entry_Offset (T);
            end if;
            if (T.Chapter < Current
                or else (T.Chapter = Current and then Off < Page_End))
              and then (T.Chapter > Best_Ch
                        or else (T.Chapter = Best_Ch and then Off >= Best_Off))
            then
               Best := I;
               Best_Ch := T.Chapter;
               Best_Off := Off;
            end if;
         end;
      end loop;
      return Best;
   end Contents_Here;

   procedure Go_To_Entry
     (V : in out FS.Volume; I : Positive; Moved : out Boolean)
   is
      T   : constant Books.Target := Books.Contents_Target (Book, I);
      Was : constant Position := Where;
   begin
      --  In the chapter on the screen: its pages are laid out already
      --  (setting a large chapter again takes seconds on the device).
      if T.Chapter = Current and then Pages > 0 then
         Shown := Page_Layout.Page_Of (Starts.all, Pages, Entry_Offset (T));
         Moved := True;
         return;
      end if;
      Seek (V, T.Chapter, 1, Moved);
      if Moved then
         if Current = T.Chapter and then Pages > 0 then
            Shown := Page_Layout.Page_Of (Starts.all, Pages, Entry_Offset (T));
         end if;
      elsif Was.Chapter > 0 then
         Load (V, Was.Chapter);
         if Pages > 0 then
            Shown := Page_Layout.Page_Of (Starts.all, Pages, Was.Offset);
         end if;
      end if;
   end Go_To_Entry;

   --  Draw the image described by the chapter span at Place ("H W src").
   procedure Draw_Image
     (V     : in out FS.Volume;
      Fr    : in out Mono_Frame.Frame;
      Masks : in out Mono_Frame.Grey_Masks;
      Grey  : Boolean;
      Place : Reader_View.Image_Place)
     with Pre => Consistent and then Place.Last <= Text_Last,
          Post => Text_Last = Text_Last'Old and then Consistent
   is
      S      : Positive := Place.First;
      Spaces : Natural := 0;
      Result : Books.Status;
      Ok     : Boolean := False;
   begin
      --  src starts after the second space.
      while S <= Place.Last and then Spaces < 2 loop
         if Books.Text (Book) (S) = ' ' then
            Spaces := Spaces + 1;
         end if;
         S := S + 1;
      end loop;
      if Spaces = 2 and then S <= Place.Last then
         Books.Load_Image (V, Book, S, Place.Last, Result);
         if Result = Books.OK and then Books.Image_Size (Book) > 0 then
            Image_Draw.Draw
              (Fr, Masks, Grey,
               Books.Image (Book).all,
               Reader_View.Margin_X, Reader_View.Col_Width,
               Place.Top, Place.Height, Ok);
         end if;
      end if;
      if not Ok then
         Mono_Frame.Frame_Rect
           (Fr, Reader_View.Margin_X, Place.Top, Reader_View.Col_Width,
            Place.Height);
      end if;
   end Draw_Image;

   procedure Draw
     (V     : in out FS.Volume;
      Fr    : out Mono_Frame.Frame;
      Masks : out Mono_Frame.Grey_Masks;
      Grey  : Boolean;
      UI    : Truetype.Font;
      Title : String;
      Batt  : Status_Bar.Battery;
      Menu  : Boolean := False)
   is
      Last : constant Natural := Text_Last;
      Images : Reader_View.Image_Places;
      Count  : Natural;
   begin
      Mono_Frame.Clear (Masks);
      if Pages > 0 then
         Reader_View.Draw_Page
           (Fr, Masks, Grey and not Menu, UI, Font,
            (if Has_Code then Code_Font else Font), Metrics.all, Geo,
            Books.Text (Book) (1 .. Last),
            Starts (Shown), Work.all, Title, Batt, Shown, Pages,
            Images, Count);
         for K in 1 .. Count loop
            pragma Loop_Invariant (Consistent and then Text_Last = Last);
            Draw_Image (V, Fr, Masks, Grey and not Menu, Images (K));
         end loop;
      elsif Loaded /= Books.OK then
         Reader_View.Draw_Message
           (Fr, UI, Title, Batt, "Chapter could not be read: "
            & Loaded'Image);
      else
         Reader_View.Draw_Message (Fr, UI, Title, Batt, "No text");
      end if;
      if Menu then
         Reader_View.Draw_Menu
           (Fr, UI, Current, Chapter_Count, Shown, Pages, Has_Contents);
      end if;
   end Draw;

end Reader;
