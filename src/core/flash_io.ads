with Interfaces; use Interfaces;
with Bytes;

--  One synchronous ROM flash operation. The device body owns its aligned
--  internal-RAM bounce buffer and keeps the cache-off window entirely in
--  IRAM/ROM. No caller buffer address survives a call. Hardware/cache/core
--  coordination and ROM completion are trusted boundary obligations.
package Flash_IO
  with SPARK_Mode => On, Abstract_State => Device, Initializes => Device
is
   Sector_Size : constant := 4096;
   App_End : constant := 16#11_0000#;
   Limit : constant := 16#20_0000#;
   Chunk : constant := 1024;

   function Allowed (Addr : Unsigned_32; Len : Natural) return Boolean is
     (Addr >= App_End and then Addr < Limit and then Addr mod 4 = 0
      and then Len mod 4 = 0 and then Unsigned_64 (Len) <= Unsigned_64 (Limit - Addr));

   --  Reads initialize every output byte, including on failure. A failed
   --  program/erase may already have changed storage; neither is atomic.
   procedure Read (Addr : Unsigned_32; Data : out Bytes.Byte_Array; OK : out Boolean)
     with Global => (In_Out => Device),
          Pre => Data'Length in 4 .. Chunk and then Allowed (Addr, Data'Length);
   procedure Program (Addr : Unsigned_32; Data : Bytes.Byte_Array; OK : out Boolean)
     with Global => (In_Out => Device),
          Pre => Data'Length in 4 .. Chunk and then Allowed (Addr, Data'Length);
   procedure Erase (Addr : Unsigned_32; OK : out Boolean)
     with Global => (In_Out => Device),
          Pre => Allowed (Addr, Sector_Size) and then Addr mod Sector_Size = 0;
   function Rom_Chip_Size return Unsigned_32 with Global => Device;
end Flash_IO;
