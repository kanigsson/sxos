with ESP32S3.GPIO;
with ESP32S3.Log; use ESP32S3.Log;
with ESP32S3.SDMMC;

package body Card_IO with SPARK_Mode => Off is
   use type ESP32S3.SDMMC.Status;
   Gate_Pin : constant ESP32S3.GPIO.Pin_Id := 5;
   SD : ESP32S3.SDMMC.Card;
   Ready : Boolean := False;
   Status : ESP32S3.SDMMC.Status := ESP32S3.SDMMC.No_Card;

   procedure Power_Cycle is
   begin
      Ready := False;
      ESP32S3.GPIO.Configure (Gate_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Set (Gate_Pin);
      delay 0.080;
      ESP32S3.GPIO.Clear (Gate_Pin);
      delay 0.120;
   end Power_Cycle;

   procedure Start (Capacity : out Unsigned_64; OK : out Boolean) is
      Probe : ESP32S3.SDMMC.Block;
   begin
      ESP32S3.SDMMC.Setup
        (SD, On => ESP32S3.SDMMC.Slot1, Clk => 41, Cmd => 42, D0 => 40,
         Width => ESP32S3.SDMMC.Width_1, Data_Clock_Hz => 20_000_000);
      ESP32S3.SDMMC.Initialize (SD, Status);
      if Status = ESP32S3.SDMMC.OK then
         ESP32S3.SDMMC.Read_Block (SD, 0, Probe, Status);
      end if;
      Ready := Status = ESP32S3.SDMMC.OK;
      Capacity := (if Ready then ESP32S3.SDMMC.Capacity_Blocks (SD) else 0);
      OK := Ready;
   end Start;

   procedure Read_Blocks
     (LBA : Unsigned_32; Data : out Bytes.Byte_Array; OK : out Boolean)
   is
      --  Same byte representation, rebased to zero for the HAL. This is a
      --  temporary view of the borrowed output, never an owning pointer.
      Run : ESP32S3.SDMMC.Block_Run (0 .. Data'Length - 1)
        with Import, Address => Data'Address;
      Result : ESP32S3.SDMMC.Status;
   begin
      OK := False;
      if Ready then
         ESP32S3.SDMMC.Read_Blocks (SD, ESP32S3.SDMMC.Block_Address (LBA), Run, Result);
         OK := Result = ESP32S3.SDMMC.OK;
      end if;
      if not OK then
         for I in Data'Range loop
            Data (I) := 0;
         end loop;
      end if;
   end Read_Blocks;

   procedure Log_Status is
   begin
      Put_Line ("[card] SD init: " & ESP32S3.SDMMC.Status'Image (Status));
   end Log_Status;
end Card_IO;
