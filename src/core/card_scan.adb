with Interfaces;

package body Card_Scan
  with SPARK_Mode => On
is

   procedure Scan_Books
     (V : in out FS.Volume; L : out Shelf.List; Status : out Scan_Status)
   is
      Dir   : FS.File;
      Found : Boolean;
      Walk_Ok : Boolean;
      Sub_Ok  : Boolean;
      Books : Shelf.List;
      Folders : Shelf.Count_Type;

      --  The folder being walked (the second pass).
      Cur      : String (1 .. Shelf.Max_Name) := (others => ' ');
      Cur_Last : Shelf.Name_Length := 0;

      --  Names starting with '.' are hidden: macOS's "._x.epub" resource
      --  forks, ".Trashes", ".Spotlight-V100".
      function Hidden (Name : String) return Boolean is
        (Name'Length > 0 and then Name (Name'First) = '.');

      procedure Add (Name : String; F : FS.File; Stop : out Boolean) is
      begin
         Stop := False;
         if Hidden (Name) then
            null;
         elsif FS.Is_Directory (F) then
            --  Whole names only: a cut folder name would open nothing.
            if Name'Length < Shelf.Max_Name then
               Shelf.Add (Books, Name & "/", 0);
            end if;
         elsif Shelf.Is_Book_Name (Name) then
            Shelf.Add (Books, Name, FS.Size (F));
         end if;
      end Add;

      procedure Add_In (Name : String; F : FS.File; Stop : out Boolean) is
      begin
         Stop := False;
         if not Hidden (Name)
           and then not FS.Is_Directory (F)
           and then Shelf.Is_Book_Name (Name)
           and then Name'Length <= Shelf.Max_Name - 1 - Cur_Last
         then
            Shelf.Add (Books, Cur (1 .. Cur_Last) & "/" & Name, FS.Size (F));
         end if;
      end Add_In;

      procedure Walk is new FS.Iterate (Add);
      procedure Walk_In is new FS.Iterate (Add_In);
   begin
      Shelf.Clear (Books);
      FS.Open (V, Books_Folder, Dir, Found);
      if not Found or else not FS.Is_Directory (Dir) then
         L := Books;
         Status := No_Folder;
         return;
      end if;
      Walk (V, Dir, Walk_Ok);

      --  One level down: the books in each folder found above.
      Folders := Books.Count;
      for I in 1 .. Folders loop
         if Shelf.Is_Folder (Books, I) then
            Cur_Last := Books.Books (I).Last - 1;
            Cur (1 .. Cur_Last) := Books.Books (I).Name (1 .. Cur_Last);
            FS.Open (V, Books_Folder & "/" & Cur (1 .. Cur_Last), Dir, Found);
            if Found and then FS.Is_Directory (Dir) then
               Walk_In (V, Dir, Sub_Ok);
               Walk_Ok := Walk_Ok and then Sub_Ok;
            end if;
         end if;
      end loop;

      Shelf.Sort (Books);
      L := Books;
      Status := (if Walk_Ok then OK else Read_Error);
   end Scan_Books;

   procedure Scan_Faces
     (V : in out FS.Volume; Folder : String;
      C : out Font_Catalog.List; Status : out Scan_Status)
   is
      Dir   : FS.File;
      Found : Boolean;
      Walk_Ok : Boolean;
      Faces : Font_Catalog.List;

      procedure Add (Name : String; F : FS.File; Stop : out Boolean) is
      begin
         Stop := False;
         if not FS.Is_Directory (F) then
            Font_Catalog.Consider (Faces, Name, Interfaces.Unsigned_32 (FS.Size (F)));
         end if;
      end Add;

      procedure Walk is new FS.Iterate (Add);
   begin
      Font_Catalog.Clear (Faces);
      FS.Open (V, Folder, Dir, Found);
      if not Found or else not FS.Is_Directory (Dir) then
         C := Faces;
         Status := No_Folder;
         return;
      end if;
      Walk (V, Dir, Walk_Ok);
      Font_Catalog.Sort (Faces);
      C := Faces;
      Status := (if Walk_Ok then OK else Read_Error);
   end Scan_Faces;

   procedure Scan_Fonts
     (V : in out FS.Volume; C : out Font_Catalog.List; Status : out Scan_Status)
   is
   begin
      Scan_Faces (V, Fonts_Folder, C, Status);
   end Scan_Fonts;

   procedure Scan_Code_Fonts
     (V : in out FS.Volume; C : out Font_Catalog.List; Status : out Scan_Status)
   is
   begin
      Scan_Faces (V, Code_Fonts_Folder, C, Status);
   end Scan_Code_Fonts;

end Card_Scan;
