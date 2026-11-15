with Bytes;
with Fat32;

--  An owned ZIP directory and one extracted text member. Member bounds,
--  read results, decoded length and CRC are checked before exposing text.
--  Buffers live on the heap, not on the device's small stack; no
--  representation overlays are used.
generic
   with package FS is new Fat32 (<>);
package Zip_Archives with SPARK_Mode => On is
   Max_Member : constant := 2 * 1024 * 1024;
   Max_Directory : constant := 2 * 1024 * 1024;

   type Status is
     (OK, Not_Found, Read_Error, Not_An_Archive, Unsupported, Bad_Data, Too_Big);

   type Archive is limited private;
   type String_Access is access String
     with Predicate => String_Access = null or else
       (String_Access.all'First = 1 and then String_Access.all'Length <= Max_Member);

   function Is_Open (A : Archive) return Boolean;
   function Has_Text (A : Archive) return Boolean;

   --  Open a copy of F's read cursor, closing A's previous archive.
   procedure Open
     (V : in out FS.Volume; F : FS.File; A : in out Archive; Result : out Status)
     with Post => Is_Open (A) = (Result = OK) and then not Has_Text (A);
   procedure Close (A : in out Archive)
     with Post => not Is_Open (A) and then not Has_Text (A);

   --  Replace the current member. On any error no member is exposed.
   --  Empty members still have their stream/length and CRC checked.
   procedure Extract
     (V : in out FS.Volume; A : in out Archive; Path : String;
      Result : out Status)
     with Pre => Is_Open (A),
          Post => Is_Open (A) and then Has_Text (A) = (Result = OK),
          Always_Terminates => False;

   --  An observation lasts until the caller's enclosing scope ends. While
   --  it is live, SPARK prevents extracting, releasing or closing A.
   function Text (A : Archive) return not null access constant String
     with Pre => Has_Text (A),
          Post => Text'Result'First = 1
                  and then Text'Result'Length <= Max_Member;

   --  Move the member to its longer-lived owner (e.g. the EPUB's OPF).
   procedure Take_Text (A : in out Archive; Into : in out String_Access)
     with Pre => Has_Text (A) and then Into = null,
          Post => Is_Open (A) = Is_Open (A)'Old
                  and then not Has_Text (A) and then Into /= null
                  and then Into'First = 1 and then Into'Length <= Max_Member;
   procedure Release_Text (A : in out Archive)
     with Post => Is_Open (A) = Is_Open (A)'Old and then not Has_Text (A);

private
   use type Bytes.Byte_Array_Access;
   type Archive is limited record
      File : FS.File;
      Directory : Bytes.Byte_Array_Access;
      Member : String_Access;
   end record;

   function Is_Open (A : Archive) return Boolean is (A.Directory /= null);
   function Has_Text (A : Archive) return Boolean is (A.Member /= null);
   function Text (A : Archive) return not null access constant String is (A.Member);
end Zip_Archives;
