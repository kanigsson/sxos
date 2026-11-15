with Fat32;
with Inflate;
with Interfaces;

--  Read a file extent into Inflate's physical byte-array type, without
--  overlays or file-sized conversion temporaries. Only a sector is copied.
generic
   with package FS is new Fat32 (<>);
package Inflate_Files with SPARK_Mode => On is
   type Read_Status is (OK, Short_Read, Read_Error);
   --  On error Into may contain a partially read prefix; use the data only
   --  after OK. Its elements remain initialized on every return.
   procedure Read_Exact
     (V : in out FS.Volume; F : in out FS.File;
      Offset : Interfaces.Unsigned_32;
      Into : in out Inflate.Byte_Array; Result : out Read_Status);
end Inflate_Files;
