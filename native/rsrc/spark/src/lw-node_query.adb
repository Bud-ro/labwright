with Lw.Graph_Ids; use Lw.Graph_Ids;

package body Lw.Node_Query is

   function Role_For (Class : U16) return U8 is
   begin
      if Of_Class (Class, Loop_Tunnel) or else Of_Class (Class, Case_Tunnel) or else Of_Class (Class, Disable_Tunnel)
        or else Of_Class (Class, In_Place_Tunnel)
      then
         return Code (Tunnel);
      elsif Of_Class (Class, Left_Shift_Register) then
         return Code (Shift_Left);
      elsif Of_Class (Class, Right_Shift_Register) then
         return Code (Shift_Right);
      elsif Of_Class (Class, Iteration) then
         return Code (Iteration_Role);
      elsif Of_Class (Class, Count) then
         return Code (Count_Role);
      elsif Of_Class (Class, Conditional) then
         return Code (Loop_Condition);
      elsif Of_Class (Class, Tunnel_Condition) then
         return Code (Tunnel_Condition_Role);
      elsif Of_Class (Class, Case_Selector) then
         return Code (Selector_Role);
      elsif Of_Class (Class, Sequence_Tunnel) or else Of_Class (Class, Sequence_Local) then
         return Code (Sequence_Tunnel_Role);
      elsif Of_Class (Class, Sequence_Frame_Tunnel) then
         return Code (Frame_Tunnel);
      end if;
      return No_Role;
   end Role_For;

   function Is_Sub_Vi_Call (Class : U16) return Boolean is
     (Of_Class (Class, Sub_Vi_Call) or else Of_Class (Class, Static_Vi_Reference)
      or else Of_Class (Class, Polymorphic_Vi_Call) or else Of_Class (Class, Class_Method_Call)
      or else Of_Class (Class, Strict_Static_Vi_Reference) or else Of_Class (Class, Property_Node)
      or else Of_Class (Class, Class_Method_Call_Alt));

   function Auto_Indexes (Objects : Object_Row_Array; R : Big) return Boolean is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Tunnel_Indexer) and then Objects (C).Flags /= 0 then
            return True;
         end if;
         C := Child_End (Objects, C);
      end loop;
      return False;
   end Auto_Indexes;

   function Is_Sink
     (Objects : Object_Row_Array; Facts : Facts_Array; Ref_Rows : U32_Array; References : Reference_Row_Array;
      Key     : U64_Array; Order : U32_Array; E : Big) return Boolean
   is
      Found : Boolean;
      Oid   : U32;
      D     : Maybe_Row;
   begin
      if Of_Class (Class_Of (Objects, E), Panel_Terminal) then
         First_Ref (Facts, Ref_Rows, References, E, Ref_Value (Dco_Ref), Found, Oid);
         if Found then
            D := Find (Objects, Key, Order, Oid);
            if D /= No_Row and then not In_Diagram (Objects, D) and then Of_Class (Class_Of (Objects, D), Dco)
              and then Facts (D).Has_Type_Desc
            then
               return Has (Objects (D).Flags, Indicator);
            end if;
         end if;
      end if;
      return Has (Objects (E).Flags, Sink) or else Has (Objects (E).Flags, Input);
   end Is_Sink;

   function Frame_Above (Objects : Object_Row_Array; Slots : Slot_Array; R : Big) return U32 is
      P : Maybe_Row := Parent_Of (Objects, R);
   begin
      while P /= No_Row loop
         pragma Loop_Invariant (P in 0 .. R - 1);
         pragma Loop_Variant (Decreases => P);
         if Slots (P).Frame_Of /= None then
            return Slots (P).Frame_Of;
         end if;
         P := Parent_Of (Objects, P);
      end loop;
      return None;
   end Frame_Above;

   function Node_Above (Objects : Object_Row_Array; Slots : Slot_Array; R : Big) return U32 with
     Pre => Slotted (Objects, Slots) and then Has_Row (Objects, R)
   is
      Q : Maybe_Row := Parent_Of (Objects, R);
   begin
      while Q /= No_Row loop
         pragma Loop_Invariant (Q in 0 .. R - 1);
         pragma Loop_Variant (Decreases => Q);
         if Slots (Q).Node_Of /= None then
            return Slots (Q).Node_Of;
         end if;
         Q := Parent_Of (Objects, Q);
      end loop;
      return None;
   end Node_Above;

   function Inside_Of (Objects : Object_Row_Array; Slots : Slot_Array; R : Big) return U32 is
      P : Maybe_Row := Parent_Of (Objects, R);
   begin
      while P /= No_Row loop
         pragma Loop_Invariant (P in 0 .. R - 1);
         pragma Loop_Variant (Decreases => P);
         if Role_Of (Objects, P) = Code (Frame_Role) and then Slots (P).Frame_Of = None then
            return Node_Above (Objects, Slots, P);
         end if;
         P := Parent_Of (Objects, P);
      end loop;
      return None;
   end Inside_Of;

   function Inner
     (Objects : Object_Row_Array; Slots : Slot_Array; Frames : Frame_Row_Array; Structure : Big; H : Big)
      return Boolean
   is
      P : Maybe_Row := Parent_Of (Objects, H);
      F : U32;
   begin
      while P /= No_Row loop
         pragma Loop_Invariant (P in 0 .. H - 1);
         pragma Loop_Variant (Decreases => P);
         if Of_Class (Class_Of (Objects, P), Frame) then
            F := Slots (P).Frame_Of;
            return F /= None and then Big (F) < Frames'Length
              and then Frames (Big (F)).Structure = Slots (Structure).Structure_Of;
         end if;
         P := Parent_Of (Objects, P);
      end loop;
      return False;
   end Inner;

   function Belongs (Objects : Object_Row_Array; Structure : Big; Rec : Big) return Boolean is
      P : Maybe_Row := Parent_Of (Objects, Rec);
   begin
      while P /= No_Row loop
         pragma Loop_Invariant (P in 0 .. Rec - 1);
         pragma Loop_Variant (Decreases => P);
         if P = Structure then
            return True;
         end if;
         if not Of_Class (Class_Of (Objects, P), Terminal_Holder) and then not Of_Class (Class_Of (Objects, P), Sequence_Frame)
           and then not Has_Role (Class_Of (Objects, P))
         then
            return False;
         end if;
         P := Parent_Of (Objects, P);
      end loop;
      return False;
   end Belongs;

   function Right_Child (Objects : Object_Row_Array; Rec : Big) return Maybe_Row with
     Pre  => Has_Row (Objects, Rec),
     Post => Right_Child'Result = No_Row or else Has_Row (Objects, Right_Child'Result)
   is
      Stop : constant Big := Child_End (Objects, Rec);
      C    : Big := Rec + 1;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > Rec and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Right_Shift_Register) then
            return C;
         end if;
         C := Child_End (Objects, C);
      end loop;
      return No_Row;
   end Right_Child;

   function Right_Partner
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Slots      : Slot_Array;
      Rec        : Big) return Maybe_Row
   is
      Child : constant Maybe_Row := Right_Child (Objects, Rec);
      Stop  : constant Big := Big'Min (Big (Facts (Rec).Ref_End), Ref_Rows'Length);
      K     : Big;
      T     : Big;
      P     : Maybe_Row;
   begin
      if Child /= No_Row then
         return Child;
      end if;
      for At_Ref in Big (Facts (Rec).Ref_First) .. Stop - 1 loop
         K := Big (Ref_Rows (At_Ref));
         if K < References'Length and then References (K).Target /= None
           and then Big (References (K).Target) < Objects'Length
         then
            T := Big (References (K).Target);
            if Facts (T).Range_Of = Facts (Rec).Range_Of and then Of_Class (Class_Of (Objects, T), Right_Shift_Register)
            then
               return T;
            end if;
         end if;
      end loop;
      P := Parent_Of (Objects, Rec);
      if P /= No_Row and then Of_Class (Class_Of (Objects, P), Right_Shift_Register) then
         return P;
      end if;
      if Slots (Rec).Right_Of /= None and then Big (Slots (Rec).Right_Of) < Objects'Length then
         return Big (Slots (Rec).Right_Of);
      end if;
      return No_Row;
   end Right_Partner;

   function Record_Box (Objects : Object_Row_Array; Facts : Facts_Array; Rec : Big) return Maybe_Rect is
     (if Objects (Rec).Has_Bounds /= 0 then Bounds_Of (Objects, Rec) else Facts (Rec).Term_Bounds);

   procedure Holders
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Rec        : Big;
      List       : in out U32_Array;
      N          : out Length)
   is
      Stop : constant Big := Big'Min (Big (Facts (Rec).Ref_End), Ref_Rows'Length);
      K    : Big;
      M    : Maybe_Row;
      Kind : U32;
   begin
      N := 0;
      for Pass in Ref_Kind range Child_Ref .. Dco_Ref loop
         pragma Loop_Invariant (N <= List'Length);
         Kind := Ref_Value (Pass);
         for At_Ref in Big (Facts (Rec).Ref_First) .. Stop - 1 loop
            pragma Loop_Invariant (N <= List'Length);
            K := Big (Ref_Rows (At_Ref));
            if K < References'Length and then References (K).Kind = Kind then
               M := Find_Near (Objects, Facts, Key, Order, Rec, References (K).Target_Oid);
               if M /= No_Row and then Of_Class (Class_Of (Objects, M), Terminal_Holder)
                 and then not Listed (List, N, U32 (M)) and then N < List'Length
               then
                  List (N) := U32 (M);
                  N := N + 1;
               end if;
            end if;
         end loop;
      end loop;
   end Holders;

   function Row_In (Objects : Object_Row_Array; V : U32) return Maybe_Row is
     (if Objects'First = 0 and then Big (V) < Objects'Length then Big (V) else No_Row);

   function Entry_Row (Objects : Object_Row_Array; List : U32_Array; K : Big) return Maybe_Row is
     (Row_In (Objects, List (K)));

end Lw.Node_Query;
