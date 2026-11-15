with Ada.Unchecked_Deallocation;
with Interfaces; use Interfaces;

with Plain_Text;
with Xhtml_Text;
with Xml_Scan;

package body Book_Source with SPARK_Mode => On is
   use type Bytes.Byte_Array_Access;
   use type Shelf.Book_Format;

   procedure Free is new Ada.Unchecked_Deallocation
     (Bytes.Byte_Array, Bytes.Byte_Array_Access);
   procedure Free is new Ada.Unchecked_Deallocation
     (String, String_Access);
   procedure Free is new Ada.Unchecked_Deallocation
     (String, Archives.String_Access);
   procedure Free is new Ada.Unchecked_Deallocation
     (Opf.Span_Array, Span_Array_Access);
   procedure Free is new Ada.Unchecked_Deallocation
     (Index_Array, Index_Array_Access);

   procedure Free is new Ada.Unchecked_Deallocation
     (Xhtml_Text.Anchor_Array, Anchor_Array_Access);
   procedure Free is new Ada.Unchecked_Deallocation
     (Toc.Line_Array, Line_Array_Access);
   procedure Free is new Ada.Unchecked_Deallocation
     (Target_Array, Target_Array_Access);

   type Item_Array_Access is access Opf.Item_Array;
   procedure Free is new Ada.Unchecked_Deallocation
     (Opf.Item_Array, Item_Array_Access);

   --  Make Buf hold at least N bytes (N >= 1), keeping it if it does.
   procedure Reserve (Buf : in out Bytes.Byte_Array_Access; N : Positive)
     with Pre => Buf = null or else (Buf'First = 0 and then Buf'Last < Natural'Last),
          Post => Buf /= null and then Buf'First = 0 and then Buf'Last < Natural'Last
                  and then Buf'Length >= N
   is
   begin
      if Buf = null or else Buf'Length < N then
         Free (Buf);
         Buf := new Bytes.Byte_Array (0 .. N - 1);
      end if;
   end Reserve;

   procedure Reserve (Buf : in out String_Access; N : Positive)
     with Pre => N < Natural'Last,
          Post => Buf /= null and then Buf'First = 1 and then Buf'Length >= N
   is
   begin
      if Buf = null or else Buf'Length < N then
         Free (Buf);
         Buf := new String'(1 .. N => ' ');
      end if;
   end Reserve;

   procedure Close (B : in out Book)
     with Refined_Post => Empty_Buffers (B)
   is
   begin
      Archives.Close (B.Archive);
      Free (B.Opf_Path);
      Free (B.Opf_Doc);
      Free (B.Spine);
      Free (B.Whole);
      Free (B.Starts);
      Free (B.Packed);
      Free (B.Text);
      Free (B.Anchors);
      Free (B.Lines);
      Free (B.Labels);
      Free (B.Targets);
      Free (B.Chapter_Path);
      B.Format := Shelf.Unknown;
      B.Lang := (First => 1, Last => 0);
      B.Nav_Href := (First => 1, Last => 0);
      B.Ncx_Href := (First => 1, Last => 0);
      B.Anchor_Count := 0;
      B.Entries := 0;
      B.Chapters := 0;
      B.Text_Last := 0;
   end Close;

   --  Read Into'Length bytes of B.File from Offset; all or nothing.
   procedure Read_Exact
     (V      : in out FS.Volume;
      F      : in out FS.File;
      Offset : Unsigned_32;
      Into   : out Bytes.Byte_Array;
      Result : out Status)
     with Pre => Into'Last < Natural'Last,
          Relaxed_Initialization => Into,
          Post => Into'Initialized
   is
      Count   : Natural;
      Read_Ok : Boolean;
   begin
      FS.Read (V, F, Offset, Into, Count, Read_Ok);
      Result := (if not Read_Ok then Read_Error
                 elsif Count /= Into'Length then Not_A_Book
                 else OK);
      if Result /= OK then
         --  A failed partial read never leaves an uninitialized owned buffer.
         for I in Into'Range loop
            Into (I) := 0;
            pragma Loop_Invariant (Into (Into'First .. I)'Initialized);
         end loop;
      end if;
   end Read_Exact;

   function Book_Status (Result : Archives.Status) return Status is
     (case Result is
         when Archives.OK => OK,
         when Archives.Not_Found => Not_Found,
         when Archives.Read_Error => Read_Error,
         when Archives.Not_An_Archive => Not_A_Book,
         when Archives.Unsupported => Unsupported,
         when Archives.Bad_Data => Bad_Data,
         when Archives.Too_Big => Too_Big);

   procedure Extract
     (V : in out FS.Volume; A : in out Archives.Archive; Path : String; Result : out Status)
     with Pre => Archives.Is_Open (A),
          Post => Archives.Is_Open (A) and then Archives.Has_Text (A) = (Result = OK)
   is
      Archive_Result : Archives.Status;
   begin
      Archives.Extract (V, A, Path, Archive_Result);
      Result := Book_Status (Archive_Result);
   end Extract;

   function Member_Size (B : Book) return Natural is
     (if Archives.Has_Text (B.Archive) then Archives.Text (B.Archive)'Length else 0)
     with Post => Member_Size'Result <= Archives.Max_Member;

   procedure Open_Epub (V : in out FS.Volume; B : in out Book; Result : out Status)
     with Pre => Empty_Buffers (B) and then B.Format = Shelf.EPUB,
          Post => Valid (B) and then (B.Chapters > 0) = (Result = OK)
                  and then B.Text_Last = 0 and then B.Anchor_Count = 0 and then B.Entries = 0
   is
      Archive_Result : Archives.Status;
   begin
      Archives.Open (V, B.File, B.Archive, Archive_Result);
      Result := Book_Status (Archive_Result);
      if Result /= OK then
         return;
      end if;

      --  container.xml names the OPF.
      Extract (V, B.Archive, Opf.Container_Path, Result);
      if Result /= OK then
         Result := (if Result = Not_Found then Not_A_Book else Result);
         return;
      end if;
      declare
         Container : String renames Archives.Text (B.Archive).all;
         Root : constant Xml_Scan.Span := Opf.Rootfile (Container);
      begin
         if Xml_Scan.Is_Empty (Root) then
            Result := Not_A_Book;
            return;
         end if;
         B.Opf_Path := new String'(1 .. Root.Last - Root.First + 1 => ' ');
         B.Opf_Path.all := Container (Root.First .. Root.Last);
      end;

      Extract (V, B.Archive, B.Opf_Path.all, Result);
      if Result /= OK then
         Result := (if Result = Not_Found then Not_A_Book else Result);
         return;
      end if;
      Archives.Take_Text (B.Archive, B.Opf_Doc);
      B.Lang := Opf.Language (B.Opf_Doc.all);

      declare
         Doc_View : constant access constant String := B.Opf_Doc;
         Doc : String renames Doc_View.all;
         Items : Item_Array_Access :=
           new Opf.Item_Array (1 .. Natural'Max (Opf.Count_Items (Doc), 1));
         Item_Count : Natural;
      begin
         Opf.Read_Manifest (Doc, Items.all, Item_Count);
         Opf.Toc_Hrefs (Items (1 .. Item_Count), B.Nav_Href, B.Ncx_Href);
         B.Spine := new Opf.Span_Array
           (1 .. Natural'Max (Opf.Count_Itemrefs (Doc), 1));
         Opf.Read_Spine (Doc, Items (1 .. Item_Count), B.Spine.all, B.Chapters);
         Free (Items);
      end;
      Result := (if B.Chapters = 0 then Not_A_Book else OK);
   end Open_Epub;

   procedure Grow_Starts (Buf : in out Index_Array_Access; Capacity : Positive)
     with Pre => Buf /= null and then Buf'Length < Capacity
                 and then Capacity <= Max_Normalized + 1,
          Post => Buf /= null and then Buf'Length = Capacity
   is
      Expanded : Index_Array_Access := new Index_Array (1 .. Capacity);
   begin
      for I in Buf'Range loop
         Expanded (I) := Buf (I);
      end loop;
      Free (Buf);
      Buf := Expanded;
   end Grow_Starts;

   procedure Open_Text (V : in out FS.Volume; B : in out Book; Result : out Status)
     with Pre => Empty_Buffers (B) and then B.Format = Shelf.TXT,
          Post => Valid (B) and then (B.Chapters > 0) = (Result = OK)
                  and then B.Text_Last = 0 and then B.Anchor_Count = 0 and then B.Entries = 0
   is
      Size : constant Unsigned_32 := FS.Size (B.File);
      Last : Natural;
      Count : Natural := 0;
      From  : Positive;
   begin
      if Size > Max_Text_File then
         Result := Too_Big;
         return;
      end if;
      Reserve (B.Packed, Natural'Max (Natural (Size), 1));
      Read_Exact (V, B.File, 0, B.Packed (0 .. Natural (Size) - 1), Result);
      if Result /= OK then
         return;
      end if;
      declare
         Raw_View : constant access constant Bytes.Byte_Array := B.Packed;
         Raw : Bytes.Byte_Array renames Raw_View (0 .. Natural (Size) - 1);
      begin
         B.Whole := new String'(1 .. Natural'Max (Plain_Text.Output_Bound (Raw), 1) => ' ');
         Plain_Text.Normalize (Raw, B.Whole.all, Last);
      end;
      Free (B.Packed);   --  the raw file is no longer needed

      --  Record sections in one pass. Keep an extra slot for the final
      --  sentinel; grow the small heap index when necessary.
      B.Starts := new Index_Array (1 .. 32);
      From := 1;
      while From <= Last loop
         pragma Loop_Invariant (From <= Last + 1 and then Count < From);
         pragma Loop_Invariant
           (B.Starts /= null and then Count < B.Starts'Length
            and then B.Starts'Length <= Max_Normalized + 1);
         pragma Loop_Invariant
           (B.Whole /= null and then Last <= B.Whole'Last and then Last <= Max_Normalized);
         pragma Loop_Invariant (B.Format = Shelf.TXT and then Valid (B));
         pragma Loop_Variant (Increases => From);
         if Count = B.Starts'Length - 1 then
            Grow_Starts (B.Starts, Positive'Min (2 * B.Starts'Length, Max_Normalized + 1));
         end if;
         Count := Count + 1;
         B.Starts (Count) := From;
         From := Plain_Text.Section_End (B.Whole (1 .. Last), From, Section_Size) + 1;
      end loop;
      B.Starts (Count + 1) := Last + 1;
      B.Chapters := Count;
      Result := (if Count = 0 then Not_A_Book else OK);
   end Open_Text;

   procedure Open
     (V      : in out FS.Volume;
      Name   : String;
      B      : in out Book;
      Result : out Status)
   is
      Found : Boolean;
      Path : String (1 .. Max_Path) := (others => ' ');
      Last : Natural;
   begin
      Close (B);
      if Books_Folder'Length >= Max_Path
        or else Name'Length > Max_Path - 1 - Books_Folder'Length
      then
         Result := Too_Big;
         return;
      end if;
      Last := Books_Folder'Length + 1 + Name'Length;
      Path (1 .. Books_Folder'Length) := Books_Folder;
      Path (Books_Folder'Length + 1) := '/';
      Path (Books_Folder'Length + 2 .. Last) := Name;
      FS.Open (V, Path (1 .. Last), B.File, Found);
      if not Found then
         Result := Not_Found;
         return;
      end if;
      B.Format := Shelf.Format_Of (Name);
      case B.Format is
         when Shelf.EPUB    => Open_Epub (V, B, Result);
         when Shelf.TXT     => Open_Text (V, B, Result);
         when Shelf.Unknown => Result := Not_A_Book;
      end case;
      if Result /= OK then
         Close (B);
      end if;
   end Open;

   procedure Load
     (V      : in out FS.Volume;
      B      : in out Book;
      I      : Positive;
      Result : out Status)
   is
   begin
      B.Text_Last := 0;
      B.Anchor_Count := 0;
      if B.Format = Shelf.TXT then
         declare
            First : constant Positive := B.Starts (I);
            Last  : constant Natural := B.Starts (I + 1) - 1;
         begin
            if First > Last + 1 or else Last > B.Whole'Last then
               Result := Bad_Data;
               return;
            end if;
            Reserve (B.Text, Natural'Max (Last - First + 1, 1));
            B.Text (1 .. Last - First + 1) := B.Whole (First .. Last);
            B.Text_Last := Last - First + 1;
            Result := OK;
         end;
         return;
      end if;

      declare
         Path    : String (1 .. Max_Path);
         Last    : Natural;
         Path_Ok : Boolean;
      begin
         if not Xml_Scan.Within (B.Opf_Doc.all, B.Spine (I)) then
            Result := Bad_Data;
            return;
         end if;
         Opf.Resolve (B.Opf_Path.all, B.Opf_Doc (B.Spine (I).First .. B.Spine (I).Last),
                      Path, Last, Path_Ok);
         if not Path_Ok then
            Result := Not_Found;
            return;
         end if;
         Free (B.Chapter_Path);
         B.Chapter_Path := new String'(Path (1 .. Last));
         Extract (V, B.Archive, Path (1 .. Last), Result);
      end;
      if Result /= OK then
         return;
      end if;
      Reserve (B.Text, Natural'Max (Member_Size (B), 1));
      if B.Anchors = null then
         B.Anchors := new Xhtml_Text.Anchor_Array (1 .. Max_Anchors);
      end if;
      declare
         Doc : String renames Archives.Text (B.Archive).all;
      begin
         Xhtml_Text.Convert
           (Doc, B.Text (1 .. Member_Size (B)), B.Text_Last,
            B.Anchors.all, B.Anchor_Count);
      end;
      Archives.Release_Text (B.Archive);
   end Load;

   function Anchor_Offset
     (B : Book; Hash : Interfaces.Unsigned_32) return Natural is
   begin
      for K in 1 .. B.Anchor_Count loop
         if B.Anchors (K).Hash = Hash then
            return B.Anchors (K).Offset;
         end if;
      end loop;
      return 0;
   end Anchor_Offset;

   --  The hash of the archive path Href leads to from the document at
   --  Base, or 0 (Ok False) if it does not resolve.
   procedure Path_Hash
     (Base : String;
      Href : String;
      Hash : out Unsigned_32;
      Ok   : out Boolean)
     with Post => (if not Ok then Hash = 0)
   is
      Path : String (1 .. Max_Path);
      Last : Natural;
   begin
      Opf.Resolve (Base, Href, Path, Last, Ok);
      Hash := (if Ok then Xhtml_Text.Id_Hash (Path (1 .. Last)) else 0);
   end Path_Hash;

   --  Fixed-size decimal formatting avoids unconstrained 'Image temporaries
   --  and gives callers an explicit bound for a fallback chapter label.
   Label_Size : constant := 7 + Positive'Width;
   procedure Chapter_Label (I : Positive; Into : in out String; Last : out Natural)
     with Pre => Into'First = 1 and then Into'Length >= Label_Size,
          Post => Last in 9 .. Label_Size
   is
      Numerals : String (1 .. Positive'Width - 1) := (others => '0');
      N : Natural := I;
      First : Positive := Numerals'First;
   begin
      for P in reverse Numerals'Range loop
         Numerals (P) := Character'Val (Character'Pos ('0') + N mod 10);
         N := N / 10;
         if N = 0 then
            First := P;
            exit;
         end if;
      end loop;
      Into (1 .. 8) := "Chapter ";
      Last := 8 + Numerals'Last - First + 1;
      Into (9 .. Last) := Numerals (First .. Numerals'Last);
   end Chapter_Label;

   --  One entry per chapter, "Chapter N": for a book without a usable
   --  table of contents.
   procedure Contents_From_Spine (B : in out Book)
     with Pre => Valid (B) and then Has_Contents (B)
                 and then B.Entries = 0 and then B.Lines = null
                 and then B.Labels = null and then B.Targets = null,
          Post => Valid (B) and then B.Chapters = B.Chapters'Old
                  and then B.Text_Last = B.Text_Last'Old
   is
      Last : Natural := 0;
   begin
      B.Lines := new Toc.Line_Array (1 .. B.Chapters);
      B.Targets := new Target_Array (1 .. B.Chapters);
      B.Labels := new String'(1 .. B.Chapters * Label_Size => ' ');
      for I in 1 .. B.Chapters loop
         pragma Loop_Invariant (Last <= (I - 1) * Label_Size);
         declare
            Label : String (1 .. Label_Size) := (others => ' ');
            Len : Natural;
         begin
            Chapter_Label (I, Label, Len);
            B.Labels (Last + 1 .. Last + Len) := Label (1 .. Len);
            B.Lines (I) := (Level => 1, First => Last + 1, Last => Last + Len);
            B.Targets (I) := (Chapter => I, others => <>);
            Last := Last + Len;
         end;
      end loop;
      B.Entries := B.Chapters;
   end Contents_From_Spine;

   procedure Load_Image
     (V      : in out FS.Volume;
      B      : in out Book;
      First  : Positive;
      Last   : Natural;
      Result : out Status)
   is
      Path    : String (1 .. Max_Path);
      Path_Last : Natural;
      Path_Ok : Boolean;
   begin
      Archives.Release_Text (B.Archive);
      if not Archives.Is_Open (B.Archive) or else B.Chapter_Path = null then
         Result := Not_Found;
         return;
      end if;
      Opf.Resolve (B.Chapter_Path.all, B.Text (First .. Last), Path, Path_Last, Path_Ok);
      if not Path_Ok then
         Result := Not_Found;
         return;
      end if;
      Extract (V, B.Archive, Path (1 .. Path_Last), Result);
   end Load_Image;

   --  Read the table of contents from the nav document (Is_Nav) or NCX
   --  at Href, into B.Lines etc.; B.Entries = 0 and nothing allocated if
   --  it gives no entries.
   procedure Read_Contents
     (V      : in out FS.Volume;
      B      : in out Book;
      Href   : Xml_Scan.Span;
      Is_Nav : Boolean)
     with Pre => Valid (B) and then Has_Contents (B)
                 and then B.Entries = 0 and then B.Lines = null
                 and then B.Labels = null and then B.Targets = null,
          Post => Valid (B) and then Has_Contents (B)
                  and then B.Chapters = B.Chapters'Old
                  and then B.Text_Last = B.Text_Last'Old
                  and then (if B.Entries = 0 then B.Lines = null
                            and then B.Labels = null and then B.Targets = null)
   is
      Result : Status := Not_Found;
      Path   : String (1 .. Max_Path);
      Last   : Natural;
      Path_Ok     : Boolean;
   begin
      B.Entries := 0;
      if Xml_Scan.Is_Empty (Href) or else not Xml_Scan.Within (B.Opf_Doc.all, Href) then
         return;
      end if;
      Opf.Resolve (B.Opf_Path.all, B.Opf_Doc (Href.First .. Href.Last),
                   Path, Last, Path_Ok);
      if Path_Ok then
         Extract (V, B.Archive, Path (1 .. Last), Result);
      end if;
      if not Path_Ok or else Result /= OK or else Member_Size (B) = 0 then
         return;
      end if;

      declare
         type Item_Array_Access is access Toc.Item_Array;
         procedure Free is new Ada.Unchecked_Deallocation
           (Toc.Item_Array, Item_Array_Access);
         type Hash_Array is array (Positive range <>) of Unsigned_32
           with Default_Component_Value => 0;
         type Hash_Array_Access is access Hash_Array;
         procedure Free is new Ada.Unchecked_Deallocation
           (Hash_Array, Hash_Array_Access);

         Doc_Path : constant String := Path (1 .. Last);
         Doc      : String renames Archives.Text (B.Archive).all;
         Items    : Item_Array_Access := new Toc.Item_Array
           (1 .. Natural'Max (Toc.Count_Links (Doc, Is_Nav), 1));
         Count    : Natural;
         --  The hash of each chapter's archive path (0 if it does not
         --  resolve).
         Spine    : Hash_Array_Access := new Hash_Array (1 .. B.Chapters);
         Room      : Natural := 0;   --  for all the labels
         Max_Label : Natural := 0;
         Min_Level : Toc.Level_Type := Toc.Max_Level;
         Next      : Natural := 0;   --  where to start looking in Spine
         Tmp       : String_Access;
         N         : Natural := 0;   --  entries kept
         Used      : Natural := 0;   --  of B.Labels
      begin
         Toc.Read (Doc, Is_Nav, Items.all, Count);
         for I in 1 .. B.Chapters loop
            pragma Warnings
              (GNATprove, Off, """Path_Ok"" is set by ""Path_Hash"" but not used*",
               Reason => "Path_Hash stores zero on failure; only the hash is used here");
            if Xml_Scan.Within (B.Opf_Doc.all, B.Spine (I)) then
               Path_Hash (B.Opf_Path.all,
                          B.Opf_Doc (B.Spine (I).First .. B.Spine (I).Last),
                          Spine (I), Path_Ok);
            end if;
            pragma Warnings
              (GNATprove, On, """Path_Ok"" is set by ""Path_Hash"" but not used*");
         end loop;
         for I in 1 .. Count loop
            pragma Loop_Invariant (Room < Natural'Last and then Max_Label <= Doc'Length);
            declare
               Len : constant Natural :=
                 (if Xml_Scan.Is_Empty (Items (I).Label) then 0
                  else Items (I).Label.Last - Items (I).Label.First + 1);
            begin
               if Len > Natural'Last - Label_Size - 1 - Room then
                  Free (Items);
                  Free (Spine);
                  return; -- no representable buffer for these labels
               end if;
               if Len > 0 then
                  Room := Room + Len;
                  Max_Label := Natural'Max (Max_Label, Len);
               end if;
               Room := Room + Label_Size;   --  "Chapter N" for an empty label
            end;
         end loop;
         B.Lines := new Toc.Line_Array (1 .. Natural'Max (Count, 1));
         B.Targets := new Target_Array (1 .. Natural'Max (Count, 1));
         B.Labels := new String'(1 .. Natural'Max (Room, 1) => ' ');
         Tmp := new String'(1 .. Natural'Max (Max_Label, Label_Size) => ' ');

         for I in 1 .. Count loop
            pragma Loop_Invariant (N < I and then Next < B.Chapters);
            pragma Loop_Invariant
              (B.Lines /= null and then B.Lines'Length >= Count
               and then B.Targets /= null and then B.Targets'Length >= Count);
            pragma Loop_Invariant (B.Labels /= null and then Used <= B.Labels'Length);
            pragma Loop_Invariant (Tmp /= null and then Tmp'Length >= Label_Size);
            pragma Loop_Invariant (Valid (B) and then Has_Contents (B));
            declare
               It      : constant Toc.Item := Items (I);
               Href    : String renames Doc (It.Href.First .. It.Href.Last);
               Sharp   : Natural := 0;
               H       : Unsigned_32;
               Chapter : Natural := 0;
               T_Last  : Natural := 0;
               J       : Positive;
            begin
               for K in Href'Range loop
                  if Href (K) = '#' then
                     Sharp := K;
                     exit;
                  end if;
               end loop;
               --  The file (Resolve drops the fragment), searched from the
               --  previous entry's chapter on: entries mostly follow the
               --  spine.
               Path_Hash (Doc_Path, Href, H, Path_Ok);
               if Path_Ok then
                  for K in 0 .. B.Chapters - 1 loop
                     J := (Next + K) mod B.Chapters + 1;
                     if Spine (J) = H then
                        Chapter := J;
                        Next := J - 1;
                        exit;
                     end if;
                  end loop;
               end if;

               if Chapter /= 0 then
                  if not Xml_Scan.Is_Empty (It.Label) then
                     Xhtml_Text.Convert
                       (Doc (It.Label.First .. It.Label.Last),
                        Tmp (1 .. Natural'Min
                          (It.Label.Last - It.Label.First + 1, Tmp'Length)),
                        T_Last);
                     for K in 1 .. T_Last loop
                        if Tmp (K) = Xhtml_Text.Paragraph_Break then
                           Tmp (K) := ' ';
                        end if;
                     end loop;
                  end if;
                  if T_Last = 0 then
                     Chapter_Label (Chapter, Tmp (1 .. Label_Size), T_Last);
                  end if;
                  if T_Last > B.Labels'Length - Used then
                     N := 0; -- discard a TOC whose labels do not fit
                     exit;
                  end if;
                  N := N + 1;
                  B.Labels (Used + 1 .. Used + T_Last) := Tmp (1 .. T_Last);
                  B.Lines (N) := (Level => It.Level, First => Used + 1,
                                  Last => Used + T_Last);
                  Used := Used + T_Last;
                  B.Targets (N) :=
                    (Chapter    => Chapter,
                     Has_Anchor => Sharp >= Href'First and then Sharp < Href'Last,
                     Anchor     =>
                       (if Sharp >= Href'First and then Sharp < Href'Last
                        then Xhtml_Text.Id_Hash (Href (Sharp + 1 .. Href'Last))
                        else 0));
                  Min_Level := Toc.Level_Type'Min (Min_Level, It.Level);
               end if;
            end;
         end loop;

         --  A toc nested one level deeper than it needs (an outer list
         --  around everything) starts at level 1 all the same.
         for I in 1 .. N loop
            pragma Loop_Invariant (B.Lines /= null and then N <= B.Lines'Length);
            if B.Lines (I).Level >= Min_Level then
               B.Lines (I).Level := B.Lines (I).Level - (Min_Level - 1);
            end if;
         end loop;
         B.Entries := N;
         Free (Items);
         Free (Spine);
         Free (Tmp);
      end;
      Archives.Release_Text (B.Archive);
      if B.Entries = 0 then
         Free (B.Lines);
         Free (B.Labels);
         Free (B.Targets);
      end if;
   end Read_Contents;

   procedure Load_Contents (V : in out FS.Volume; B : in out Book) is
   begin
      if B.Lines /= null then
         return;
      end if;
      --  Clear any empty table before trying the metadata's alternatives.
      Free (B.Labels);
      Free (B.Targets);
      declare
         Href : constant Xml_Scan.Span := B.Nav_Href;
      begin
         Read_Contents (V, B, Href, Is_Nav => True);
      end;
      if B.Entries = 0 then
         declare
            Href : constant Xml_Scan.Span := B.Ncx_Href;
         begin
            Read_Contents (V, B, Href, Is_Nav => False);
         end;
      end if;
      if B.Entries = 0 then
         Contents_From_Spine (B);
      end if;
   end Load_Contents;
   procedure Language (B : Book; Into : out String; Last : out Natural) is
   begin
      Into := (others => ' ');
      Last := 0;
      if B.Opf_Doc /= null and then Xml_Scan.Within (B.Opf_Doc.all, B.Lang)
        and then B.Lang.Last >= B.Lang.First
      then
         Last := Natural'Min (Into'Length, B.Lang.Last - B.Lang.First + 1);
         if Last > 0 then
            Into (1 .. Last) :=
              B.Opf_Doc (B.Lang.First .. B.Lang.First + (Last - 1));
         end if;
      end if;
   end Language;
end Book_Source;
