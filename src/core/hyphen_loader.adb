with Ada.Unchecked_Deallocation;

with Bytes;
with Interfaces;

package body Hyphen_Loader
  with SPARK_Mode => On,
       Refined_State => (State => (Loaded_Tag, Loaded_Last, Asked, Current))
is
   use type Interfaces.Unsigned_32;
   use type Hyphenation.Storage.Handle;

   type String_Access is access String;
   procedure Free is new Ada.Unchecked_Deallocation (String, String_Access);

   Max_Tag : constant := 35;

   --  The tag asked for last (normalised) and what it gave.
   Loaded_Tag  : String (1 .. Max_Tag) := (others => ' ');
   Loaded_Last : Natural range 0 .. Max_Tag := 0;
   Asked       : Boolean := False;
   Current     : Hyphenation.Storage.Handle;

   --  Letters kept before / after a break, as TeX sets them per language.
   procedure Minimums (Primary : String; Left, Right : out Positive) is
   begin
      Left := 2;
      Right :=
        (if Primary = "en" or else Primary = "fr" or else Primary = "pt"
         then 3 else 2);
   end Minimums;

   --  The usual variant for a bare language code.
   function Variant (Primary : String) return String
     with Post => Variant'Result'Length <= Max_Tag;
   function Variant (Primary : String) return String is
     (if Primary = "de" then "de-1996"
      elsif Primary = "en" then "en-us"
      elsif Primary = "el" then "el-monoton"
      elsif Primary = "no" then "nb"
      else "");

   --  A small read buffer keeps the conversion to String explicit without
   --  allocating a second file-sized buffer or making an address overlay.
   procedure Read_Text
     (V : in out FS.Volume; F : in out FS.File;
      Text : out String_Access; Ok : out Boolean)
     with Pre => FS.Size (F) in 1 .. Interfaces.Unsigned_32 (Positive'Last - 1),
          Post => (if Ok then Text /= null and then Text'First = 1
                     and then Text'Last < Positive'Last
                   else Text = null)
   is
      Size : constant Positive := Positive (FS.Size (F));
      Chunk : Bytes.Byte_Array (0 .. 511) with Relaxed_Initialization;
      Pos : Natural := 0;
      Count : Natural;
   begin
      begin
         Text := new String'(1 .. Size => ' ');
      exception
         when Storage_Error =>
            Text := null;
            Ok := False;
            return;
      end;
      while Pos < Size loop
         pragma Loop_Invariant (Pos <= Size);
         pragma Loop_Invariant (Text /= null and then Text'First = 1
                                and then Text'Last = Size);
         declare
            Want : constant Positive := Positive'Min (Chunk'Length, Size - Pos);
         begin
            FS.Read (V, F, Interfaces.Unsigned_32 (Pos),
                     Chunk (0 .. Want - 1), Count, Ok);
            if not Ok or else Count /= Want then
               Free (Text);
               Ok := False;
               return;
            end if;
            for I in 0 .. Want - 1 loop
               Text (Pos + I + 1) := Character'Val (Chunk (I));
            end loop;
            Pos := Pos + Want;
         end;
      end loop;
      Ok := True;
   end Read_Text;

   --  Read and build Folder/hyph-<Name>.pat.txt; no patterns on failure.
   procedure Load
     (V : in out FS.Volume; Name, Primary : String;
      T : out Hyphenation.Storage.Handle)
     with Pre => Name'Length <= Max_Tag
   is
      F : FS.File;
      Found, Ok : Boolean;
      Text : String_Access;
      Left, Right : Positive;
   begin
      T := Hyphenation.Storage.No_Patterns;
      if Name = "" then
         return;
      end if;
      FS.Open (V, Folder & "/hyph-" & Name & ".pat.txt", F, Found);
      if not Found or else FS.Is_Directory (F) or else FS.Size (F) = 0
        or else FS.Size (F) >= Interfaces.Unsigned_32 (Positive'Last)
      then
         return;
      end if;
      pragma Warnings
        (GNATprove, Off, """F"" is set by ""Read_Text"" but not used*",
         Reason => "the file cursor is not needed after the complete read");
      Read_Text (V, F, Text, Ok);
      pragma Warnings
        (GNATprove, On, """F"" is set by ""Read_Text"" but not used*");
      if Ok then
         Minimums (Primary, Left, Right);
         pragma Warnings
           (GNATprove, Off, """Ok"" is set by ""Create"" but not used*",
            Reason => "the returned No_Patterns handle represents failure");
         Hyphenation.Storage.Create (Text.all, Left, Right, T, Ok);
         pragma Warnings
           (GNATprove, On, """Ok"" is set by ""Create"" but not used*");
      end if;
      Free (Text);
   end Load;

   procedure Select_Language
     (V        : in out FS.Volume;
      Tag      : String;
      Patterns : out Hyphenation.Storage.Handle)
   is
      Norm : String (1 .. Natural'Min (Tag'Length, Max_Tag));
      Dash : Natural := Norm'Last;
   begin
      for I in Norm'Range loop
         declare
            C : constant Character := Tag (Tag'First + (I - 1));
         begin
            Norm (I) :=
              (if C in 'A' .. 'Z' then Character'Val (Character'Pos (C) + 32)
               elsif C = '_' then '-'
               else C);
         end;
      end loop;
      for I in reverse Norm'Range loop
         pragma Loop_Invariant (Dash <= Norm'Last);
         if Norm (I) = '-' then
            Dash := I - 1;
         end if;
      end loop;

      if not (Asked and then Norm = Loaded_Tag (1 .. Loaded_Last)) then
         pragma Warnings
           (GNATprove, Off, """Current"" constituent of ""State"" is set by ""Release"" but not used*",
            Reason => "the old storage is released before replacing the handle");
         Hyphenation.Storage.Release (Current);
         pragma Warnings
           (GNATprove, On, """Current"" constituent of ""State"" is set by ""Release"" but not used*");
         declare
            Primary : constant String := Norm (1 .. Dash);
         begin
            Load (V, Norm, Primary, Current);
            if not Hyphenation.Storage.Valid (Current) and then Primary /= Norm then
               Load (V, Primary, Primary, Current);
            end if;
            if not Hyphenation.Storage.Valid (Current) then
               Load (V, Variant (Primary), Primary, Current);
            end if;
         end;
         Loaded_Tag (1 .. Norm'Length) := Norm;
         Loaded_Last := Norm'Length;
         Asked := True;
      end if;
      Patterns := Current;
   end Select_Language;

   procedure Release is
   begin
      Hyphenation.Storage.Release (Current);
      Asked := False;
   end Release;

end Hyphen_Loader;
