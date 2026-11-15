with Interfaces;
with Zip_Archives;

with Bytes;
with Fat32;
with Opf;
with Shelf;
with Toc;
with Xhtml_Text;
with Xml_Scan;

--  Open a book from /Books and hand out its text one chapter at a time.
--
--  EPUB: only the ZIP central directory and the package document (OPF)
--  stay in memory; each chapter is read, inflated, checked against its
--  CRC and converted to text when it is loaded. Chapters and the central
--  directory are each limited to 2 MiB. TXT: the file is read and
--  normalised whole, then served in sections of about Section_Size bytes.
--
--  Text is in the form Xhtml_Text and Plain_Text produce: UTF-8 paragraphs
--  separated by LF. The book owns its metadata, text and contents buffers;
--  callers receive read-only observations. Archive I/O and extracted text
--  ownership are in the SPARK Zip_Archives component.
generic
   with package FS is new Fat32 (<>);
   Books_Folder : String;
package Book_Source with SPARK_Mode => On is

   type Status is
     (OK,
      Not_Found,     --  no such file, or an archive member is missing
      Read_Error,    --  the card failed
      Not_A_Book,    --  not a ZIP / no container.xml / no OPF / empty spine
      Unsupported,   --  a compression method other than stored or deflate
      Bad_Data,      --  corrupt compressed data or a CRC mismatch
      Too_Big);      --  a path, chapter, directory or TXT file over its limit

   --  Uncompressed size of one EPUB chapter's XHTML; the loader needs
   --  decoded bytes plus a text copy while extracting; compressed storage
   --  is freed before that copy. The ZIP directory is limited separately.
   Max_Chapter : constant := 2 * 1024 * 1024;
   --  A whole .txt file.
   Max_Text_File : constant := 3 * 1024 * 1024;
   --  Target size of the sections a .txt file is served in.
   Section_Size : constant := 64 * 1024;
   --  A filesystem path, including Books_Folder and its separator, or a
   --  resolved archive path. Oversized names are rejected before copying.
   Max_Path : constant := 1024;

   --  Anchors (element ids) recorded per EPUB chapter; later ones are
   --  not found.
   Max_Anchors : constant := 4096;

   type Book is limited private;

   function Chapter_Count (B : Book) return Natural
     with Post => Chapter_Count'Result <= 3 * Max_Text_File;

   --  Number of loaded table-of-contents entries; zero until Load_Contents.
   function Contents_Count (B : Book) return Natural
     with Post => Contents_Count'Result <= 3 * Max_Text_File;

   --  The book's language as its metadata gives it (an EPUB's
   --  <dc:language>, e.g. "de" or "en-US"); empty if unknown, as for TXT.
   function Language (B : Book) return String;

   --  Copy a bounded metadata prefix without a temporary full-length string.
   procedure Language (B : Book; Into : out String; Last : out Natural)
     with Pre => Into'First = 1, Post => Last <= Into'Length;

   --  Load chapter I's text; it is Text (B) (1 .. Text_Last (B)) until the
   --  next Load or Close. A live observation prevents either mutation in
   --  SPARK; end its scope before loading another chapter.
   procedure Load
     (V      : in out FS.Volume;
      B      : in out Book;
      I      : Positive;
      Result : out Status)
     with Pre => I <= Chapter_Count (B),
          Post => Chapter_Count (B) = Chapter_Count (B)'Old
                  and Contents_Count (B) = Contents_Count (B)'Old;

   function Text_Last (B : Book) return Natural
     with Post => Text_Last'Result < Natural'Last;
   function Text (B : Book) return access constant String
     with Post => (if Text'Result = null then Text_Last (B) = 0
                   else Text'Result'First = 1
                     and then Text_Last (B) <= Text'Result'Length);

   --  Read the image at the relative path in chapter text First .. Last.
   --  Image (B) borrows the octets until the next Load_Image, Load,
   --  Load_Contents or Close. The chapter text remains available.
   procedure Load_Image
     (V      : in out FS.Volume;
      B      : in out Book;
      First  : Positive;
      Last   : Natural;
      Result : out Status)
     with Pre => First <= Last and then Last <= Text_Last (B),
          Post => Chapter_Count (B) = Chapter_Count (B)'Old
                  and Text_Last (B) = Text_Last (B)'Old
                  and Contents_Count (B) = Contents_Count (B)'Old
                  and (if Result /= OK then Image_Size (B) = 0);

   function Image_Size (B : Book) return Natural;
   function Image (B : Book) return not null access constant String
     with Pre => Image_Size (B) > 0;

   --  Where the element with id Hash (Xhtml_Text.Id_Hash) starts in the
   --  loaded chapter's text; 0 if the chapter has no such anchor.
   function Anchor_Offset
     (B : Book; Hash : Interfaces.Unsigned_32) return Natural;

   --  The table of contents.  Only EPUBs have one: a TXT file's sections
   --  are arbitrary cuts.
   function Has_Contents (B : Book) return Boolean;

   --  Read the table of contents, unless it is already in memory: the
   --  nav document's, or the NCX's if that gives none (see Toc), each
   --  entry's target resolved to a chapter and an anchor.  Entries whose file is not a chapter are
   --  left out.  A book with no usable one gets an entry per chapter
   --  ("Chapter N").  Uses the member buffer, not the chapter's text.
   procedure Load_Contents (V : in out FS.Volume; B : in out Book)
     with Pre => Has_Contents (B),
          Post => Chapter_Count (B) = Chapter_Count (B)'Old
                  and Text_Last (B) = Text_Last (B)'Old;

   --  Entries I in 1 .. Contents_Count (B) (0 before Load_Contents):
   --  Contents_Lines (B) (I), with labels in Contents_Labels (B).
   function Contents_Lines (B : Book) return access constant Toc.Line_Array
     with Post => (if Contents_Lines'Result = null then Contents_Count (B) = 0
                   else Contents_Lines'Result'First = 1
                     and then Contents_Count (B) <= Contents_Lines'Result'Length);
   function Contents_Labels (B : Book) return access constant String
     with Post => (if Contents_Labels'Result = null then Contents_Count (B) = 0
                   else Contents_Labels'Result'First = 1);

   --  Where entry I leads: a chapter, and perhaps an anchor in it.
   type Target is record
      Chapter    : Positive := 1;
      Has_Anchor : Boolean := False;
      Anchor     : Interfaces.Unsigned_32 := 0;
   end record;

   function Contents_Target (B : Book; I : Positive) return Target
     with Pre => I <= Contents_Count (B);

   --  Open Books_Folder/Name, closing whatever B had open.
   procedure Open
     (V      : in out FS.Volume;
      Name   : String;
      B      : in out Book;
      Result : out Status)
     with Post => (Chapter_Count (B) > 0) = (Result = OK)
                  and then Text_Last (B) = 0 and then Contents_Count (B) = 0;

   procedure Close (B : in out Book)
     with Post => Chapter_Count (B) = 0 and then Text_Last (B) = 0
                  and then Contents_Count (B) = 0;

private
   Max_Normalized : constant := 3 * Max_Text_File;
   subtype Chapter_Number is Natural range 0 .. Max_Normalized;
   type String_Access is access String
     with Predicate => String_Access = null or else
       (String_Access.all'First = 1 and then String_Access.all'Last < Natural'Last);
   type Line_Array_Access is access Toc.Line_Array
     with Predicate => Line_Array_Access = null or else Line_Array_Access.all'First = 1;
   package Archives is new Zip_Archives (FS);
   type Span_Array_Access is access Opf.Span_Array
     with Predicate => Span_Array_Access = null or else Span_Array_Access.all'First = 1;
   type Index_Array is array (Positive range <>) of Positive
     with Default_Component_Value => 1;
   type Index_Array_Access is access Index_Array
     with Predicate => Index_Array_Access = null or else
       (Index_Array_Access.all'First = 1 and then Index_Array_Access.all'Last <= Max_Normalized + 1);
   type Anchor_Array_Access is access Xhtml_Text.Anchor_Array
     with Predicate => Anchor_Array_Access = null or else Anchor_Array_Access.all'First = 1;
   type Target_Array is array (Positive range <>) of Target;
   type Target_Array_Access is access Target_Array
     with Predicate => Target_Array_Access = null or else Target_Array_Access.all'First = 1;

   function Valid (B : Book) return Boolean;
   function Empty_Buffers (B : Book) return Boolean;

   type Book is limited record
      Format   : Shelf.Book_Format := Shelf.Unknown;
      File     : FS.File;
      Chapters : Chapter_Number := 0;

      --  EPUB: the central directory, the OPF's path and text, and the
      --  spine as spans of hrefs into that text.
      Archive  : Archives.Archive;
      Opf_Path : String_Access;
      Opf_Doc  : Archives.String_Access;
      Spine    : Span_Array_Access;
      Lang     : Xml_Scan.Span;   --  in Opf_Doc
      --  The nav document's and the NCX's hrefs, in Opf_Doc (empty if
      --  none).
      Nav_Href : Xml_Scan.Span;
      Ncx_Href : Xml_Scan.Span;

      --  The loaded chapter's anchors.
      Anchors  : Anchor_Array_Access;
      Anchor_Count : Natural := 0;

      --  The table of contents, once loaded.
      Lines    : Line_Array_Access;
      Labels   : String_Access;
      Targets  : Target_Array_Access;
      Entries  : Chapter_Number := 0;

      --  TXT: the whole normalised text and where each section starts
      --  (Chapters + 1 entries; the last is one past the end).
      Whole    : String_Access;
      Starts   : Index_Array_Access;

      --  Raw TXT bytes and the current chapter after markup conversion.
      Packed   : Bytes.Byte_Array_Access;
      Text     : String_Access;
      Text_Last : Natural := 0;
      --  The loaded chapter's archive path: its images are relative to it.
      Chapter_Path : String_Access;
   end record with Type_Invariant => Valid (Book);

   use type Archives.String_Access;

   use type Shelf.Book_Format;
   function Valid (B : Book) return Boolean is
     ((if B.Chapters > 0 then
         (if B.Format = Shelf.TXT then
            B.Whole /= null and then B.Starts /= null
            and then B.Chapters < B.Starts'Length
          else B.Format = Shelf.EPUB and then Archives.Is_Open (B.Archive)
            and then B.Opf_Path /= null and then B.Opf_Doc /= null
            and then B.Spine /= null and then B.Chapters <= B.Spine'Length))
      and then (if B.Text_Last > 0 then B.Text /= null and then B.Text_Last <= B.Text'Length)
      and then (if B.Anchor_Count > 0 then B.Anchors /= null
                and then B.Anchor_Count <= B.Anchors'Length)
      and then (if B.Entries > 0 then B.Lines /= null and then B.Labels /= null
                and then B.Targets /= null and then B.Entries <= B.Lines'Length
                and then B.Entries <= B.Targets'Length));

   use type Bytes.Byte_Array_Access;
   function Empty_Buffers (B : Book) return Boolean is
     (B.Chapters = 0 and then B.Text_Last = 0 and then B.Anchor_Count = 0
      and then B.Entries = 0 and then not Archives.Is_Open (B.Archive)
      and then not Archives.Has_Text (B.Archive)
      and then B.Opf_Path = null and then B.Opf_Doc = null and then B.Spine = null
      and then B.Whole = null and then B.Starts = null and then B.Packed = null
      and then B.Chapter_Path = null
      and then B.Text = null and then B.Anchors = null and then B.Lines = null
      and then B.Labels = null and then B.Targets = null);

   function Chapter_Count (B : Book) return Natural is (B.Chapters);
   function Language (B : Book) return String is
     (if B.Opf_Doc = null or else not Xml_Scan.Within (B.Opf_Doc.all, B.Lang)
      then "" else Xml_Scan.Text (B.Opf_Doc.all, B.Lang));
   function Text (B : Book) return access constant String is (B.Text);
   function Text_Last (B : Book) return Natural is (B.Text_Last);
   function Image_Size (B : Book) return Natural is
     (if Archives.Has_Text (B.Archive) then Archives.Text (B.Archive)'Length else 0);
   function Image (B : Book) return not null access constant String is
     (Archives.Text (B.Archive));
   function Has_Contents (B : Book) return Boolean is
     (Shelf."=" (B.Format, Shelf.EPUB) and then B.Chapters > 0);
   function Contents_Count (B : Book) return Natural is (B.Entries);
   function Contents_Lines (B : Book) return access constant Toc.Line_Array is (B.Lines);
   function Contents_Labels (B : Book) return access constant String is (B.Labels);
   function Contents_Target (B : Book; I : Positive) return Target is
     (B.Targets (I));
end Book_Source;
