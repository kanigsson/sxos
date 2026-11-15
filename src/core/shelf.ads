with Interfaces; use Interfaces;

--  The books found in /Books: a bounded list of file names, sorted for
--  display.  Names are UTF-8.  Only files the reader can open (.epub, .txt)
--  belong here; the scanner filters with Is_Book_Name.
package Shelf
  with SPARK_Mode => On
is
   Max_Books : constant := 256;
   Max_Name  : constant := 128;   --  bytes of UTF-8; longer names are cut

   subtype Count_Type is Natural range 0 .. Max_Books;
   subtype Index is Positive range 1 .. Max_Books;
   subtype Name_Length is Natural range 0 .. Max_Name;

   type Book is record
      Name : String (1 .. Max_Name) := (others => ' ');
      Last : Name_Length := 0;
      Size : Unsigned_32 := 0;       --  file size, part of the saved-state key
   end record;

   type Book_Array is array (Index) of Book;

   type List is record
      Books : Book_Array;
      Count : Count_Type := 0;
   end record;

   procedure Clear (L : out List)
     with Post => L.Count = 0;

   --  Append, unless the list is full (then the book is dropped).  A name
   --  longer than Max_Name is cut at a UTF-8 code-point boundary.
   procedure Add (L : in out List; Name : String; Size : Unsigned_32);

   function Name (L : List; I : Index) return String
     with Pre => I <= L.Count,
          Post => Name'Result'First = 1 and then Name'Result'Last <= Max_Name;

   --  One level of folders under /Books.  A folder is an entry whose name
   --  ends in '/' ("Papers/"); a book in it is named "Papers/x.epub", so
   --  that Books_Folder/Name opens it.  Up_Name is the entry that leads
   --  from a folder back to /Books.
   Up_Name : constant String := "../";

   function Is_Folder (L : List; I : Index) return Boolean
     with Pre => I <= L.Count;

   function Is_Up (L : List; I : Index) return Boolean
     with Pre => I <= L.Count;

   --  Name without its folder and extension, for display; a folder's name
   --  without the '/'.
   function Title (L : List; I : Index) return String
     with Pre  => I <= L.Count,
          Post => Title'Result'First = 1
                  and then Title'Result'Last <= Max_Name;

   --  The folder part of entry I's name ("" for one directly in /Books
   --  and for a folder itself).
   function Folder_Of (L : List; I : Index) return String
     with Pre  => I <= L.Count,
          Post => Folder_Of'Result'First = 1
                  and then Folder_Of'Result'Last <= Max_Name;

   --  View := what the Library shows for Folder ("" for /Books itself):
   --  there, the folders and the books directly in /Books; in a folder,
   --  Up_Name and the folder's books.  All_Books is the whole scan, sorted,
   --  so View is sorted too.  View is filled in place (it is large).
   procedure Select_Folder
     (All_Books : List; Folder : String; View : in out List)
     with Pre => Folder'Length <= Max_Name;

   --  Case-insensitive (ASCII letters) byte order.
   procedure Sort (L : in out List);

   --  True for *.epub and *.txt, any letter case.
   function Is_Book_Name (Name : String) return Boolean;

   type Book_Format is (EPUB, TXT, Unknown);
   function Format_Of (Name : String) return Book_Format;

end Shelf;
