with Lw.Graph_Ids;   use Lw.Graph_Ids;
with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Constants;

package body Lw.Controls is

   Bubble_Depth : constant := 12;

   function Record_In (Records : Record_Array; Pool : Byte_Array; Rec_Row : U32) return Boolean is
     (Records'First = 0 and then Pool'First = 0 and then Rec_Row /= None and then Big (Rec_Row) < Records'Length
      and then Fits (Pool'Length, Big (Records (Big (Rec_Row)).Value), Big (Records (Big (Rec_Row)).Extent)));

   function Has_Items (Records : Record_Array; Pool : Byte_Array; Facts : Facts_Array; R : Big) return Boolean is
     (Records'First = 0 and then Pool'First = 0 and then Record_In (Records, Pool, Facts (R).String_Table)
      and then Lw.Constants.Valid_Items (Pool, Big (Records (Big (Facts (R).String_Table)).Value),
                                         Big (Records (Big (Facts (R).String_Table)).Extent)))
   with Pre => Facts'First = 0 and then R in 0 .. Facts'Length - 1 and then Pool'First = 0;

   function Is_Control_Terminal (Code : U16) return Boolean is
     (Of_Class (Code, Numeric) or else Of_Class (Code, Boolean_Control) or else Of_Class (Code, Enum_Ring)
      or else Of_Class (Code, Path_Control) or else Of_Class (Code, String_Control));

   function Bubbles_To (Objects : Object_Row_Array; R : Big; Display : Big) return Boolean with
     Pre => Has_Row (Objects, R)
   is
      P     : Maybe_Row := Parent_Of (Objects, R);
      Depth : Natural := 0;
   begin
      while P /= No_Row and then Depth < Bubble_Depth loop
         pragma Loop_Invariant (P < R);
         pragma Loop_Variant (Increases => Depth);
         exit when Is_Control_Terminal (Class_Of (Objects, P));
         P := Parent_Of (Objects, P);
         Depth := Depth + 1;
      end loop;
      return P = Display and then Depth < Bubble_Depth;
   end Bubbles_To;

   function Item_Source
     (Records : Record_Array; Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Display : Big)
      return Maybe_Row
   with
     Pre  => Records'First = 0 and then Has_Row (Objects, Display) and then Facts'First = 0
       and then Facts'Length = Objects'Length
       and then Pool'First = 0,
     Post => Item_Source'Result = No_Row or else Has_Row (Objects, Item_Source'Result)
   is
   begin
      if Has_Items (Records, Pool, Facts, Display) then
         return Display;
      end if;
      for R in Display + 1 .. Big (Objects (Display).End_Of) - 1 loop
         exit when R >= Objects'Length;
         if Has_Items (Records, Pool, Facts, R) and then Bubbles_To (Objects, R, Display) then
            return R;
         end if;
      end loop;
      return No_Row;
   end Item_Source;

   procedure Parse_Items
     (Records : Record_Array; Pool : Byte_Array; Facts : Facts_Array; R : Big; Items : in out Text_Array;
      N       : in out Control_Counts)
   with
     Pre  => Records'First = 0 and then Facts'First = 0 and then R in 0 .. Facts'Length - 1 and then Pool'First = 0
       and then Items'First = 0
       and then N.Items <= Items'Length,
     Post => N.Items <= Items'Length and then N.Items >= N.Items'Old and then N.Rows = N.Rows'Old
       and then N.Typed = N.Typed'Old
   is
      Rec_Row : constant U32 := Facts (R).String_Table;
      Base    : Big;
      Len     : Big;
      I       : Big := 0;
      L       : Big;
   begin
      if not Record_In (Records, Pool, Rec_Row) then
         return;
      end if;
      Base := Big (Records (Big (Rec_Row)).Value);
      Len := Big (Records (Big (Rec_Row)).Extent);
      while I < Len loop
         pragma Loop_Invariant (I in 0 .. Len - 1 and then N.Items <= Items'Length and then N.Rows = N.Rows'Loop_Entry
                                and then N.Typed = N.Typed'Loop_Entry and then N.Items >= N.Items'Loop_Entry);
         pragma Loop_Variant (Increases => I);
         L := Big (Pool (Base + I));
         I := I + 1;
         if L /= 0 then
            if N.Items = Items'Length then
               N.Failed := True;
               return;
            end if;
            Items (N.Items) := (Content => (First => U32 (Base + I), Len => U32 (L)));
            N.Items := N.Items + 1;
            I := I + L;
         end if;
      end loop;
   end Parse_Items;

   function Display_Of
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      R          : Big) return Maybe_Row
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0
       and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, R),
     Post => Display_Of'Result = No_Row or else Has_Row (Objects, Display_Of'Result)
   is
      Found : Boolean;
      Oid   : U32;
      D     : Maybe_Row := No_Row;
      Stop  : constant Big := Child_End (Objects, R);
      C     : Big := R + 1;
   begin
      First_Ref (Facts, Ref_Rows, References, R, Ref_Value (Ddo_Ref), Found, Oid);
      if Found then
         D := Find_Near (Objects, Facts, Key, Order, R, Oid);
      end if;
      if D /= No_Row then
         return D;
      end if;
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Role_Of (Objects, C) = Code (Control_Role) then
            return C;
         end if;
         C := Child_End (Objects, C);
      end loop;
      return No_Row;
   end Display_Of;

   procedure One_Control
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      R          : Big;
      Items      : in out Text_Array;
      N          : in out Control_Counts;
      Row        : out Control_Row)
   with
     Pre  => Records'First = 0 and then Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0
       and then Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
       and then Has_Row (Objects, R) and then Items'First = 0 and then N.Items <= Items'Length,
     Post => N.Items <= Items'Length and then N.Rows = N.Rows'Old and then N.Typed = N.Typed'Old
   is
      Display : constant Maybe_Row := Display_Of (Objects, Facts, Ref_Rows, References, Key, Order, R);
      First   : constant Length := N.Items;
      Source  : Maybe_Row;
   begin
      Row := (Object => U32 (R), Display => Raw_Row (Display), Type_Of => Objects (R).Type_Of, Pane_Terminal => None,
              Indicator => (if Has (Objects (R).Flags, Indicator) then 1 else 0), Range_Of => 0, Reserved => 0,
              Items_First => U32 (First), Items_Count => 0, Diagram_Terminal => None, Minimum => 0, Maximum => 0);
      if Display /= No_Row then
         if Facts (Display).Std_Min.Known then
            Row.Range_Of := Row.Range_Of or 1;
            Row.Minimum := F64_Bits (Facts (Display).Std_Min.Bits);
         end if;
         if Facts (Display).Std_Max.Known then
            Row.Range_Of := Row.Range_Of or 2;
            Row.Maximum := F64_Bits (Facts (Display).Std_Max.Bits);
         end if;
         Source := Item_Source (Records, Pool, Objects, Facts, Display);
         if Source /= No_Row then
            Parse_Items (Records, Pool, Facts, Source, Items, N);
         end if;
      end if;
      Row.Items_Count := U32 (N.Items - First);
   end One_Control;

   procedure Build
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Rows       : in out Control_Row_Array;
      Items      : in out Text_Array;
      Typed      : in out U32_Array;
      N          : out Control_Counts)
   is
      Row : Control_Row;
   begin
      N := (Rows => 0, Items => 0, Typed => 0, Failed => False);
      for R in Objects'Range loop
         pragma Loop_Invariant (N.Rows <= Rows'Length and then N.Items <= Items'Length and then N.Typed <= Typed'Length);
         if not In_Diagram (Objects, R) and then Of_Class (Objects (R).Class_Code, Dco) then
            One_Control (Records, Pool, Objects, Facts, Ref_Rows, References, Key, Order, R, Items, N, Row);
            if N.Rows = Rows'Length or else N.Typed = Typed'Length then
               N.Failed := True;
               return;
            end if;
            if Facts (R).Has_Type_Desc then
               Typed (N.Typed) := U32 (N.Rows);
               N.Typed := N.Typed + 1;
            end if;
            Rows (N.Rows) := Row;
            N.Rows := N.Rows + 1;
         end if;
      end loop;
   end Build;

end Lw.Controls;
