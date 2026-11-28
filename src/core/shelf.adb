package body Shelf
  with SPARK_Mode => On
is

   function Lower (C : Character) return Character is
     (if C in 'A' .. 'Z'
      then Character'Val (Character'Pos (C) + 32) else C);

   function Ends_With (Name, Suffix : String) return Boolean is
     (Name'Length >= Suffix'Length
      and then (for all K in 0 .. Suffix'Length - 1 =>
                  Lower (Name (Name'Last - Suffix'Length + 1 + K))
                  = Suffix (Suffix'First + K)));

   function Format_Of (Name : String) return Book_Format is
     (if Ends_With (Name, ".epub") then EPUB
      elsif Ends_With (Name, ".txt") then TXT
      else Unknown);

   function Is_Book_Name (Name : String) return Boolean is
     (Format_Of (Name) /= Unknown);

   procedure Clear (L : out List) is
   begin
      L := (Books => (others => (Name => (others => ' '), Last => 0, Size => 0)),
            Count => 0);
   end Clear;

   procedure Add (L : in out List; Name : String; Size : Unsigned_32) is
      N : Natural := Natural'Min (Name'Length, Max_Name);
   begin
      if L.Count = Max_Books then
         return;
      end if;
      --  Do not end inside a multi-byte sequence: back off continuation
      --  bytes (10xxxxxx) and then the lead byte they belong to.
      if N < Name'Length then
         while N > 0
           and then Character'Pos (Name (Name'First + N)) / 64 = 2
         loop
            pragma Loop_Invariant (N < Name'Length and then N <= Max_Name);
            pragma Loop_Variant (Decreases => N);
            N := N - 1;
         end loop;
      end if;
      L.Count := L.Count + 1;
      L.Books (L.Count).Name := (others => ' ');
      L.Books (L.Count).Name (1 .. N) := Name (Name'First .. Name'First - 1 + N);
      L.Books (L.Count).Last := N;
      L.Books (L.Count).Size := Size;
   end Add;

   function Name (L : List; I : Index) return String is
     (L.Books (I).Name (1 .. L.Books (I).Last));

   function Is_Folder (L : List; I : Index) return Boolean is
     (L.Books (I).Last > 0
      and then L.Books (I).Name (L.Books (I).Last) = '/');

   function Is_Up (L : List; I : Index) return Boolean is
     (L.Books (I).Last = Up_Name'Length
      and then L.Books (I).Name (1 .. Up_Name'Length) = Up_Name);

   --  S with bounds 1 .. S'Length.
   function Rebased (S : String) return String
     with Pre  => S'Length <= Max_Name,
          Post => Rebased'Result'First = 1
                  and then Rebased'Result'Last = S'Length
   is
      R : constant String (1 .. S'Length) := S;
   begin
      return R;
   end Rebased;

   --  Position of the last '/' in B.Name (1 .. Upto), or 0.
   function Last_Slash (B : Book; Upto : Name_Length) return Name_Length
     with Post => Last_Slash'Result <= Upto
   is
   begin
      for K in reverse 1 .. Upto loop
         if B.Name (K) = '/' then
            return K;
         end if;
      end loop;
      return 0;
   end Last_Slash;

   function Title (L : List; I : Index) return String is
      B     : Book renames L.Books (I);
      First : Positive;
   begin
      if Is_Up (L, I) then
         return "Library";
      elsif Is_Folder (L, I) then
         return B.Name (1 .. B.Last - 1);
      end if;
      First := Last_Slash (B, B.Last) + 1;
      for K in reverse First + 1 .. B.Last loop
         if B.Name (K) = '.' then
            return Rebased (B.Name (First .. K - 1));
         end if;
      end loop;
      return Rebased (B.Name (First .. B.Last));
   end Title;

   function Folder_Of (L : List; I : Index) return String is
      B : Book renames L.Books (I);
   begin
      if Is_Folder (L, I) then
         return "";
      end if;
      return B.Name (1 .. Natural'Max (0, Last_Slash (B, B.Last) - 1));
   end Folder_Of;

   --  Whether B belongs in the view of Folder (see Select_Folder).
   function In_View (B : Book; Folder : String) return Boolean
     with Pre => Folder'Length <= Max_Name
   is
      Slash : constant Name_Length :=
        (if B.Last = 0 then 0 else Last_Slash (B, B.Last - 1));
   begin
      if B.Last = 0 then
         return False;
      elsif Folder'Length = 0 then
         --  A book directly in /Books, or a folder ("x/").
         return Slash = 0;
      else
         --  "Folder/file": a book, not a folder, right under Folder.
         return B.Name (B.Last) /= '/'
           and then Slash = Folder'Length + 1
           and then B.Name (1 .. Folder'Length) = Folder;
      end if;
   end In_View;

   procedure Select_Folder
     (All_Books : List; Folder : String; View : in out List) is
   begin
      View.Count := 0;
      if Folder'Length > 0 then
         Add (View, Up_Name, 0);
      end if;
      --  The folders first, then the books.
      for Folders in reverse Boolean loop
         for I in 1 .. All_Books.Count loop
            if In_View (All_Books.Books (I), Folder)
              and then Is_Folder (All_Books, I) = Folders
            then
               Add (View,
                    All_Books.Books (I).Name (1 .. All_Books.Books (I).Last),
                    All_Books.Books (I).Size);
            end if;
         end loop;
      end loop;
   end Select_Folder;

   function Less (A, B : Book) return Boolean is
   begin
      for K in 1 .. Natural'Min (A.Last, B.Last) loop
         if Lower (A.Name (K)) /= Lower (B.Name (K)) then
            return Lower (A.Name (K)) < Lower (B.Name (K));
         end if;
      end loop;
      return A.Last < B.Last;
   end Less;

   procedure Sort (L : in out List) is
   begin
      --  Insertion sort: a few hundred entries, sorted once per scan.
      for I in 2 .. L.Count loop
         declare
            Item : constant Book := L.Books (I);
            J    : Natural := I - 1;
         begin
            while J >= 1 and then Less (Item, L.Books (J)) loop
               pragma Loop_Invariant (J < I);
               pragma Loop_Variant (Decreases => J);
               L.Books (J + 1) := L.Books (J);
               J := J - 1;
            end loop;
            L.Books (J + 1) := Item;
         end;
      end loop;
   end Sort;

end Shelf;
