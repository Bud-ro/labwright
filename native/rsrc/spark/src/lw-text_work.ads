with Lw.Rows;        use Lw.Rows;
with Lw.Object_Work; use Lw.Object_Work;

package Lw.Text_Work with
  Pure,
  Always_Terminates
is

   type Text_Kind is (Help, Tip, Format, Plot_Name, Symbol, Method, Item_Label, Item);

   function Code (K : Text_Kind) return U32 is (U32 (Text_Kind'Pos (K)));

   type Help_Bit is (Help_Seen, Tip_Seen);

   type Help_Bits is array (Help_Bit) of Boolean;

   type Text_Work_Row is record
      String_Table : U32;
      Runs_First   : U32;
      Runs_Count   : U32;
      Mode         : Optional;
      Has          : Help_Bits;
   end record with
     Convention => C;

   function Blank_Text_Work return Text_Work_Row is
     ((String_Table => None, Runs_First => 0, Runs_Count => 0, Mode => (False, 0), Has => [others => False]));

   type Text_Work_Array is array (Index range <>) of Text_Work_Row;

   type Found_Row is record
      Object    : U32;
      Kind      : U32;
      Record_Of : U32;
      Text      : Span;
   end record with
     Convention => C;

   type Found_Array is array (Index range <>) of Found_Row;

   type Run_Row is record
      Start : U32;
      Font  : U32;
   end record with
     Convention => C;

   type Run_Array is array (Index range <>) of Run_Row;

   type Text_Scope is record
      Stop    : U32;
      Object  : U32;
      Owner   : U32;
      Closed  : Boolean;
      Capture : Boolean;
      Id      : U16;
   end record with
     Convention => C;

   type Text_Scope_Array is array (Index range <>) of Text_Scope;

end Lw.Text_Work;
