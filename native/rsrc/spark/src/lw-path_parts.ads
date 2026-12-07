with Lw.Rows;       use Lw.Rows;
with Lw.Types;      use Lw.Types;
with Lw.Link_Paths; use Lw.Link_Paths;

package Lw.Path_Parts with
  Pure,
  Always_Terminates
is

   type Part_State is record
      Made   : Length;
      Failed : Boolean;
   end record;

   procedure Decode
     (Pool  : Byte_Array;
      S     : Span;
      Parts : in out Text_Array;
      P     : in out Part_State;
      Base  : out Path_Base)
   with
     Pre  => Pool'First = 0 and then Parts'First = 0 and then Fits (Pool'Length, Big (S.First), Big (S.Len))
       and then P.Made <= Parts'Length,
     Post => P.Made <= Parts'Length and then P.Made >= P.Made'Old;

   type Node_Path is record
      Parts_First : U32;
      Parts_Count : U32;
      Base        : U32;
   end record with
     Convention => C;

   type Node_Path_Array is array (Index range <>) of Node_Path;

end Lw.Path_Parts;
