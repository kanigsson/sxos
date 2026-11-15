with Bytes;
with Flash_IO;
with Interfaces;

package Flash_Model is
   Storage : Bytes.Byte_Array (Flash_IO.App_End .. Flash_IO.Limit - 1) := (others => 255);
   Calls : Natural := 0;
   Fail_At : Natural := Natural'Last;
   Last_Address : Interfaces.Unsigned_32 := 0;
   Last_Length : Natural := 0;
   procedure Reset;
end Flash_Model;
