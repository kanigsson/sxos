with Bytes;

package Gauge_Model is
   Registers : Bytes.Byte_Array (0 .. 255) := (others => 0);
   Reads, Writes, Pauses, Uploads : Natural := 0;
   Fail_Read, Fail_Write : Natural := Natural'Last;
   Charge : Boolean := False;
   Reported_Ready : Boolean := False;
   procedure Reset;
end Gauge_Model;
