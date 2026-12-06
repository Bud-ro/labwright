with Lw.Rows;      use Lw.Rows;
with Lw.Rules;     use Lw.Rules;
with Lw.Store;     use Lw.Store;
with Lw.Types;     use Lw.Types;
with Lw.Maps;      use Lw.Maps;

package Lw.Edit_Order with
  Always_Terminates
is

   type Phase is (Deviations_Phase, Section_Loop, Section_End, Heaps_Phase);

   function Phase_Of (Why : Refusal) return Phase is
     (if Why.Table = Code (T_Section) then Section_Loop
      elsif (Why.Table = Code (T_Heap) or else Why.Table = Code (T_Opaque)) and then Why.Rule = U32 (Code (Section_Body))
      then Section_End
      elsif Why.Table = Code (T_Heap) or else Why.Table = Code (T_Record) or else Why.Table = Code (T_Item)
      then Heaps_Phase
      else Deviations_Phase);

   procedure Check
     (Sections    : Section_Table;
      Deviations  : Deviation_Table;
      Type_Rows   : Type_Table;
      Word_Rows   : Word_Table;
      Text_Rows   : Text_Table;
      Pools       : Pool_Table;
      Maps        : Map_Table;
      Entry_Rows  : Entry_Table;
      Heap_Types  : Heap_Types_Table;
      Pool        : Bytes;
      Store       : Bytes;
      Where       : Region_Map;
      Owned       : in out Bytes;
      Type_Dev    : in out Words;
      Earlier     : Boolean;
      Earlier_Why : Refusal;
      Refused     : out Boolean;
      Why         : out Refusal);

end Lw.Edit_Order;
