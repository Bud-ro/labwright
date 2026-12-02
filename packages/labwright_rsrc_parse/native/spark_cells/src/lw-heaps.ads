with Lw.Cells;

package Lw.Heaps with
  Pure,
  Always_Terminates
is

   use Lw.Cells;

   Max_Depth : constant := 1024;

   type Tally is record
      Heaps          : U64;
      Nested         : U64;
      Opaque_Bodies  : U64;
      Stored_Lengths : U64;
      Records        : U64;
      Fallbacks      : U64;
      Tails          : U64;
      Tail_Bytes     : U64;
      Deepest        : U64;
   end record;

   Empty_Tally : constant Tally := (others => 0);

   procedure Decode_Body
     (File       : Bytes;
      From       : Offset;
      Length     : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      Kids       : in out Store;
      Content    : out Cell;
      Counts     : in out Tally;
      Gate       : Boolean;
      Ok         : in out Boolean)
   with
     Pre  =>
       Cell_Count <= S'Length
       and then Byte_Count <= Pool'Length
       and then From <= File'Length
       and then Length <= File'Length - From,
     Post =>
       Cell_Count <= S'Length
       and then Byte_Count <= Pool'Length
       and then Cell_Count >= Cell_Count'Old
       and then (if Ok then Ok'Old);

end Lw.Heaps;
