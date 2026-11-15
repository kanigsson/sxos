with Ada.Command_Line;
with Ada.Text_IO; use Ada.Text_IO;
with Ada.Unchecked_Deallocation;
with Bytes;
with Fat32;
with Image_Archives;
with Image_Blocks;
with Image_FS;
with Interfaces;
with Zip_Archives;

procedure Archive_Edges_Check is
   use type Image_Archives.Status;
   use type Image_Archives.String_Access;
   use type Image_FS.Mount_Status;
   V : Image_FS.Volume;
   F : Image_FS.File;
   A : Image_Archives.Archive;
   R : Image_Archives.Status;
   Mounted : Image_FS.Mount_Status;
   Found : Boolean;
   Saved : Image_Archives.String_Access;
   procedure Free is new Ada.Unchecked_Deallocation (String, Image_Archives.String_Access);

   procedure Open (Name : String; Expected : Image_Archives.Status) is
   begin
      Image_FS.Open (V, "Books/" & Name, F, Found);
      pragma Assert (Found);
      Image_Archives.Open (V, F, A, R);
      pragma Assert (R = Expected);
      pragma Assert (Image_Archives.Is_Open (A) = (R = Image_Archives.OK));
      pragma Assert (not Image_Archives.Has_Text (A));
   end Open;

   procedure Extract (Name : String; Expected : Image_Archives.Status) is
   begin
      Image_Archives.Extract (V, A, Name, R);
      pragma Assert (R = Expected);
      pragma Assert (Image_Archives.Is_Open (A));
      pragma Assert (Image_Archives.Has_Text (A) = (R = Image_Archives.OK));
   end Extract;

   procedure Check_Bytes (S : String) is
   begin
      pragma Assert (S'First = 1 and then S'Length = 1024);
      for I in S'Range loop
         pragma Assert (Character'Pos (S (I)) = (I - 1) mod 256);
      end loop;
   end Check_Bytes;

   procedure Check_Large (Name : String) is
   begin
      Extract (Name, Image_Archives.OK);
      declare
         View : constant access constant String := Image_Archives.Text (A);
      begin
         pragma Assert (View'Length = Image_Archives.Max_Member);
         for I in View'Range loop
            pragma Assert (Character'Pos (View (I)) = (I - 1) mod 256);
         end loop;
      end;
   end Check_Large;

   Reads : Natural := 0;
   Fail_After : Natural := Natural'Last;
   procedure Fault_Read
     (LBA : Interfaces.Unsigned_32; Data : out Bytes.Byte_Array; OK : out Boolean) is
   begin
      if Reads >= Fail_After then
         Data := (others => 0);
         OK := False;
      else
         Reads := Reads + 1;
         Image_Blocks.Read_Blocks (LBA, Data, OK);
      end if;
   end Fault_Read;
   package Fault_FS is new Fat32 (Fault_Read);
   package Fault_Archives is new Zip_Archives (Fault_FS);
   use type Fault_FS.Mount_Status;
   use type Fault_Archives.Status;
begin
   Image_Blocks.Open (Ada.Command_Line.Argument (1) & "/archive-edges.img");
   Image_FS.Mount (V, Mounted);
   pragma Assert (Mounted = Image_FS.OK);
   Open ("edges.zip", Image_Archives.OK);
   Extract ("stored-empty", Image_Archives.OK);
   pragma Assert (Image_Archives.Text (A)'Length = 0);
   Extract ("deflated-empty", Image_Archives.OK);
   pragma Assert (Image_Archives.Text (A)'Length = 0);
   Extract ("bad-empty-crc", Image_Archives.Bad_Data);
   Extract ("bad-empty-stream", Image_Archives.Bad_Data);
   Extract ("stored-mismatch", Image_Archives.Bad_Data);
   Extract ("too-big", Image_Archives.Too_Big);
   Extract ("packed-too-big", Image_Archives.Too_Big);
   Extract ("unsupported", Image_Archives.Unsupported);
   Extract ("bad-header", Image_Archives.Not_An_Archive);
   Extract ("bad-offset", Image_Archives.Not_An_Archive);
   Extract ("short-member", Image_Archives.Not_An_Archive);
   Extract ("missing", Image_Archives.Not_Found);
   Extract ("valid", Image_Archives.OK);
   declare
      Left : constant access constant String := Image_Archives.Text (A);
      Right : constant access constant String := Image_Archives.Text (A);
   begin
      Check_Bytes (Left.all);
      pragma Assert (Left.all = Right.all);
   end;
   Image_Archives.Take_Text (A, Saved);
   pragma Assert (not Image_Archives.Has_Text (A) and then Saved /= null);
   for I in 1 .. 100 loop
      Extract ("valid", Image_Archives.OK);
      Check_Bytes (Image_Archives.Text (A).all);
      Image_Archives.Release_Text (A);
      pragma Assert (not Image_Archives.Has_Text (A));
   end loop;
   --  Failure also releases a preceding member, and leaves the archive usable.
   Extract ("valid", Image_Archives.OK);
   Extract ("bad-empty-crc", Image_Archives.Bad_Data);
   Extract ("valid", Image_Archives.OK);
   Check_Large ("large-valid");
   Check_Large ("large-stored");
   Open ("large-dir.zip", Image_Archives.Too_Big);
   Open ("max-dir.zip", Image_Archives.OK);
   Extract ("absent", Image_Archives.Not_Found);
   Open ("tiny.zip", Image_Archives.Not_An_Archive);
   Open ("not-zip.zip", Image_Archives.Not_An_Archive);
   Image_Archives.Close (A);
   Image_Archives.Close (A);
   Check_Bytes (Saved.all); -- moved storage survives release/reopen/close
   Free (Saved);

   declare
      FV : Fault_FS.Volume;
      FF : Fault_FS.File;
      FA : Fault_Archives.Archive;
      FM : Fault_FS.Mount_Status;
      FR : Fault_Archives.Status;
   begin
      Fault_FS.Mount (FV, FM);
      pragma Assert (FM = Fault_FS.OK);
      Fault_FS.Open (FV, "Books/edges.zip", FF, Found);
      pragma Assert (Found);
      for N in 0 .. 2 loop
         Reads := 0;
         Fail_After := N;
         Fault_Archives.Open (FV, FF, FA, FR);
         pragma Assert (FR = Fault_Archives.Read_Error);
         pragma Assert (not Fault_Archives.Is_Open (FA));
      end loop;
      Fail_After := Natural'Last;
      Fault_Archives.Open (FV, FF, FA, FR);
      pragma Assert (FR = Fault_Archives.OK);
      for N in 0 .. 2 loop
         Reads := 0;
         Fail_After := N;
         Fault_Archives.Extract (FV, FA, "valid-stored", FR);
         pragma Assert (FR = Fault_Archives.Read_Error);
         pragma Assert (not Fault_Archives.Has_Text (FA));
      end loop;
      Fail_After := Natural'Last;
      Fault_Archives.Extract (FV, FA, "valid", FR);
      pragma Assert (FR = Fault_Archives.OK);
      Check_Bytes (Fault_Archives.Text (FA).all);
      Fault_Archives.Close (FA);
   end;
   Put_Line ("archive ownership: empty/invalid members, limits, moves, reuse and read failures passed");
end Archive_Edges_Check;
