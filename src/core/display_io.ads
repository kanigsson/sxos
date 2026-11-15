with Interfaces;
with Mono_Frame;

--  Trusted synchronous display transport. Send_Selected observes Data only
--  for the duration of the call: it must not retain an address, and returns
--  only after DMA has ceased reading/writing its buffers (including timeout).
--  Hardware completion and physical address mapping are trust obligations,
--  not consequences of the SPARK proof. The host body records the same calls.
package Display_IO
  with SPARK_Mode => On,
       Abstract_State => Device,
       Initializes => Device,
       Initial_Condition => not Selected and not Initialized
is
   subtype Byte is Interfaces.Unsigned_8;
   Transfer_Max : constant := 4_095;
   function Initialized return Boolean with Global => Device;
   function Selected return Boolean with Global => Device;

   procedure Initialize (Variant : out Byte)
     with Global => (In_Out => Device),
          Pre => not Selected,
          Post => Initialized and then not Selected;
   procedure Begin_Data
     with Global => (In_Out => Device),
          Pre => Initialized and then not Selected,
          Post => Initialized and then Selected;
   procedure End_Data
     with Global => (In_Out => Device),
          Pre => Initialized and then Selected,
          Post => Initialized and then not Selected;
   procedure Send_Selected (Data : Mono_Frame.Byte_Array)
     with Global => (In_Out => Device),
          Pre => Initialized and then Selected
            and then Data'Length in 1 .. Transfer_Max,
          Post => Initialized and then Selected;
   procedure Command (Code : Byte)
     with Global => (In_Out => Device),
          Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected;
   procedure Data_Byte (Value : Byte)
     with Global => (In_Out => Device),
          Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected;
   procedure Wait_Ready (Timeout_Ms : Positive := 10_000)
     with Global => (In_Out => Device),
          Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected;
   procedure Wait_UC_Idle (Timeout_Ms : Positive := 15_000)
     with Global => (In_Out => Device),
          Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected;
   procedure Wait_Refresh
     with Global => (In_Out => Device),
          Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected;
   procedure Reset_Panel (Low_Ms, High_Ms : Positive)
     with Global => (In_Out => Device),
          Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected;
   procedure Pause (Ms : Positive)
     with Global => (In_Out => Device),
          Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected;
   procedure Log (Message : String)
     with Global => (In_Out => Device),
          Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected;
   procedure Start_Timer
     with Global => (In_Out => Device),
          Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected;
   procedure Report_Time (Label : String)
     with Global => (In_Out => Device),
          Pre => Initialized and then not Selected,
          Post => Initialized and then not Selected;
end Display_IO;
