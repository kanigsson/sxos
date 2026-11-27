with Fat32;
with Font_Catalog;
with Shelf;

--  What the reader needs from the card at start-up: the books in /Books and
--  the font faces in /Fonts.  Generic over the Fat32 instance, so the device
--  (SD card) and the host (disk image) run the same scan.
generic
   with package FS is new Fat32 (<>);
package Card_Scan
  with SPARK_Mode => On
is
   type Scan_Status is (OK, No_Folder, Read_Error);

   Books_Folder : constant String := "Books";
   Fonts_Folder : constant String := "Fonts";
   --  The face for code blocks (Page_Layout.Use_Code_Face), apart so that
   --  it is never offered as a reading face.
   Code_Fonts_Folder : constant String := "Fonts/Code";
   --  Hyphenation patterns (Hyphen_Loader); not scanned.
   Hyphenation_Folder : constant String := "Hyphenation";

   --  Readable books (Shelf.Is_Book_Name), sorted, with one level of
   --  folders: each folder of /Books as an entry "Name/", and its books as
   --  "Name/File" (Shelf).  Deeper folders and hidden names ('.') are
   --  skipped.
   procedure Scan_Books
     (V : in out FS.Volume; L : out Shelf.List; Status : out Scan_Status);

   --  Regular .ttf faces, sorted.
   procedure Scan_Fonts
     (V : in out FS.Volume; C : out Font_Catalog.List; Status : out Scan_Status);

   --  The same in Code_Fonts_Folder.
   procedure Scan_Code_Fonts
     (V : in out FS.Volume; C : out Font_Catalog.List; Status : out Scan_Status);

end Card_Scan;
