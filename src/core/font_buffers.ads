with Bytes;
with Interfaces;

--  Owned, immutable font bytes. Handles are copyable names, not pointers:
--  release invalidates every copy, and a recycled slot gets a new generation.
--  No access value escapes this package. The slot table grows on demand.
package Font_Buffers
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is
   use type Bytes.Byte_Array_Access;
   Max_Data : constant := 2**28;
   type Handle is private;
   No_Buffer : constant Handle;

   function Valid (H : Handle) return Boolean with Global => State;
   function First (H : Handle) return Natural
     with Global => State, Pre => Valid (H), Post => First'Result < Max_Data;
   function Last (H : Handle) return Natural
     with Global => State, Pre => Valid (H), Post => Last'Result < Max_Data
            and then First (H) <= Last'Result;
   function Length (H : Handle) return Positive
     with Global => State, Pre => Valid (H), Post => Length'Result <= Max_Data
            and then Length'Result = Last (H) - First (H) + 1;
   function Contains (H : Handle; Index : Natural) return Boolean
     with Global => State;
   function Element (H : Handle; Index : Natural) return Bytes.Byte
     with Global => State, Pre => Contains (H, Index);

   --  On success storage moves into the registry and Data becomes null.
   --  On allocation failure the caller retains Data. Bounds match the
   --  TrueType parser's maximum supported file extent.
   procedure Adopt
     (Data : in out Bytes.Byte_Array_Access; H : out Handle; Ok : out Boolean)
     with Global => (In_Out => State),
          Pre => Data /= null and then Data'Length > 0
            and then Data'Last < Max_Data,
          Post => (if Ok then Data = null and Valid (H)
                   else Data /= null and H = No_Buffer);

   --  Safe also for null or stale handles; a stale handle cannot release a
   --  newer occupant of its old slot. Cached Font values may still exist,
   --  but subsequent byte reads through them fail Valid/Contains.
   procedure Release (H : in out Handle)
     with Global => (In_Out => State),
          Post => H = No_Buffer and then not Valid (H'Old);
private
   type Handle is record
      Slot : Natural := 0;
      Generation : Interfaces.Unsigned_64 := 0;
   end record;
   No_Buffer : constant Handle := (0, 0);
end Font_Buffers;
