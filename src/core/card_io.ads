with Interfaces; use Interfaces;
with Bytes;

--  Synchronous SDMMC boundary. The read borrows Data only during the call;
--  no address is retained. Every output byte is initialized on all returns.
package Card_IO
  with SPARK_Mode => On, Abstract_State => Device, Initializes => Device
is
   procedure Power_Cycle with Global => (In_Out => Device);
   procedure Start (Capacity : out Unsigned_64; OK : out Boolean)
     with Global => (In_Out => Device);
   procedure Read_Blocks
     (LBA : Unsigned_32; Data : out Bytes.Byte_Array; OK : out Boolean)
     with Global => (In_Out => Device),
          Pre => Data'Length in 512 .. Natural'Last and then Data'Length mod 512 = 0;
   procedure Log_Status with Global => (In_Out => Device);
end Card_IO;
