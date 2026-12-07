with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Graph_Ids;   use Lw.Graph_Ids;
with Lw.Spans;

package body Lw.Pane_Links is

   Conp : constant U32 := 16#434f_4e50#;
   Cpmp : constant U32 := 16#4350_4d70#;
   Fptd : constant U32 := 16#4650_5444#;
   Vctp : constant U32 := 16#5643_5450#;
   Unwired : constant U32 := 16#ffff#;
   Data_Log : constant U32 := 16#0001#;
   Record_Members : constant := 2;
   Items_Member : constant := 1;
   Index_Form : constant U32 := 0;
   Pool_Form : constant U32 := 1;
   Void_Code : constant U8 := 16#00#;

   type Pool_View is record
      Known       : Boolean;
      Types_First : U32;
      Types_Count : U32;
      Top_First   : U32;
      Top_Count   : U32;
   end record;

   function No_Pool return Pool_View is ((False, 0, 0, 0, 0));

   function View_Of (P : Type_Pool_Row) return Pool_View is (True, P.Types_First, P.Types_Count, P.Top_First, P.Top_Count);

   function At_Index (V : Pool_View; Index_Of : U32) return U32 is
     (if Index_Of < V.Types_Count and then Big (V.Types_First) + Big (Index_Of) < Big (None)
      then V.Types_First + Index_Of else None);

   function Word_At (Words : Word_Array; At_Row : Big) return U32 is
     (if At_Row in 0 .. Words'Length - 1 then Words (At_Row).Value else None) with
     Pre => Words'First = 0;

   function Top_Type (Words : Word_Array; V : Pool_View; Position : U32) return U32 is
     (if Position >= V.Top_Count then None else At_Index (V, Word_At (Words, Big (V.Top_First) + Big (Position)))) with
     Pre => Words'First = 0;

   function First_Section (Sections : Section_Array; Tag : U32) return Big with
     Pre => Sections'First = 0,
     Post => First_Section'Result in -1 .. Sections'Length - 1
   is
   begin
      for K in Sections'Range loop
         if Sections (K).Tag = Tag then
            return K;
         end if;
      end loop;
      return -1;
   end First_Section;

   function Vi_Pool (Sections : Section_Array; Pools : Pool_Array) return Pool_View with
     Pre => Sections'First = 0 and then Pools'First = 0
    is
      S : constant Big := First_Section (Sections, Vctp);
   begin
      if S < 0 or else Sections (S).Body_Table /= Code (T_Type_Pool) or else Big (Sections (S).Head) >= Pools'Length then
         return No_Pool;
      end if;
      return View_Of (Pools (Big (Sections (S).Head)));
   end Vi_Pool;

   type Resolved is record
      Known       : Boolean;
      Type_Of     : U32;
      View        : Pool_View;
      Inline_Pool : Boolean;
   end record;

   function No_Resolved return Resolved is ((False, None, No_Pool, False));

   function Type_Ref
     (Sections : Section_Array; Pools : Pool_Array; Words : Word_Array; Type_Refs : Type_Ref_Row_Array; Tag : U32)
      return Resolved
   with
     Pre => Sections'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Type_Refs'First = 0
   is
      S   : constant Big := First_Section (Sections, Tag);
      T   : Type_Ref_Row;
      V   : Pool_View;
      Row : U32;
   begin
      if S < 0 or else Sections (S).Body_Table /= Code (T_Type_Ref) or else Big (Sections (S).Head) >= Type_Refs'Length
      then
         return No_Resolved;
      end if;
      T := Type_Refs (Big (Sections (S).Head));
      if T.Form = Index_Form then
         V := Vi_Pool (Sections, Pools);
         if not V.Known or else T.Index = 0 then
            return No_Resolved;
         end if;
         Row := Top_Type (Words, V, T.Index - 1);
         return (if Row = None then No_Resolved else (True, Row, V, False));
      elsif T.Form = Pool_Form then
         if T.Pool = None or else Big (T.Pool) >= Pools'Length then
            return No_Resolved;
         end if;
         V := View_Of (Pools (Big (T.Pool)));
         Row := Top_Type (Words, V, 0);
         return (if Row = None then No_Resolved else (True, Row, V, True));
      end if;
      return No_Resolved;
   end Type_Ref;

   function Valid (Types : Type_Array; Row : U32) return Boolean is (Types'First = 0 and then Row /= None and then Big (Row) < Types'Length);

   type Members is record
      Known       : Boolean;
      First       : U32;
      Count       : U32;
      View        : Pool_View;
      Inline_Pool : Boolean;
   end record;

   function Panel_Items
     (Sections : Section_Array; Types : Type_Array; Pools : Pool_Array; Words : Word_Array;
      Type_Refs : Type_Ref_Row_Array) return Members
   with
     Pre => Sections'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Type_Refs'First = 0
   is
      None_Members : constant Members := (False, 0, 0, No_Pool, False);
      Ref          : constant Resolved := Type_Ref (Sections, Pools, Words, Type_Refs, Fptd);
      Refnum       : Type_Row;
      Record_Row   : U32;
      Items_Row    : U32;
   begin
      if not Ref.Known or else not Valid (Types, Ref.Type_Of) then
         return None_Members;
      end if;
      Refnum := Types (Big (Ref.Type_Of));
      if Refnum.Shape /= Code (Lw.Types.Refnum) or else Refnum.A /= Data_Log or else Refnum.Words_Count /= 1 then
         return None_Members;
      end if;
      Record_Row := At_Index (Ref.View, Word_At (Words, Big (Refnum.Words_First)));
      if not Valid (Types, Record_Row) or else Types (Big (Record_Row)).Shape /= Code (Cluster)
        or else Types (Big (Record_Row)).Words_Count /= Record_Members
      then
         return None_Members;
      end if;
      Items_Row := At_Index (Ref.View, Word_At (Words, Big (Types (Big (Record_Row)).Words_First) + Items_Member));
      if not Valid (Types, Items_Row) or else Types (Big (Items_Row)).Shape /= Code (Cluster) then
         return None_Members;
      end if;
      return (True, Types (Big (Items_Row)).Words_First, Types (Big (Items_Row)).Words_Count, Ref.View,
              Ref.Inline_Pool);
   end Panel_Items;

   function In_Pool (Pool : Byte_Array; S : Span) return Boolean is (Pool'First = 0 and then Fits (Pool'Length, Big (S.First), Big (S.Len)));

   function Type_Name (Pool : Byte_Array; Types : Type_Array; Row : U32) return Span with
     Pre => Pool'First = 0 and then Types'First = 0,
     Post => In_Pool (Pool, Type_Name'Result)
   is
      T : Type_Row;
      S : Span := Empty;
   begin
      if Valid (Types, Row) then
         T := Types (Big (Row));
         if T.Has_Label = 0 and then T.Shape = Code (Typedef) and then Big (T.B) < Types'Length then
            T := Types (Big (T.B));
         end if;
         if T.Has_Label /= 0 and then In_Pool (Pool, T.Label) then
            S := Lw.Spans.Trimmed (Pool, T.Label);
         end if;
      end if;
      return Lw.Spans.Within (Pool, S);
   end Type_Name;

   function Object_Of (Controls : Control_Row_Array; Typed : U32_Array; K : Big) return Big is
     (if Big (Typed (K)) < Controls'Length then Big (Controls (Big (Typed (K))).Object) else Big (None))
   with Pre => Typed'First = 0 and then Controls'First = 0 and then K in 0 .. Typed'Length - 1;

   function Control_Type (Objects : Object_Row_Array; Controls : Control_Row_Array; Typed : U32_Array; K : Big)
      return U32
   is (if Object_Of (Controls, Typed, K) < Objects'Length then Objects (Object_Of (Controls, Typed, K)).Type_Of else None)
   with Pre => Typed'First = 0 and then Objects'First = 0 and then Controls'First = 0 and then K in 0 .. Typed'Length - 1;

   function Same_Type
     (Objects : Object_Row_Array; Controls : Control_Row_Array; Typed : U32_Array; K : Big; Row : U32;
      Inline_Pool : Boolean) return Boolean
   is (Typed'First = 0 and then (Inline_Pool or else Control_Type (Objects, Controls, Typed, K) = Row))
   with Pre => Objects'First = 0 and then Controls'First = 0 and then K in 0 .. Typed'Length - 1;

   function Same_Name
     (Pool : Byte_Array; Types : Type_Array; Objects : Object_Row_Array; Controls : Control_Row_Array; Typed : U32_Array;
      K : Big; Has_Label : Boolean; Label : Span) return Boolean
   is (Pool'First = 0 and then Types'First = 0 and then Typed'First = 0 and then Has_Label and then In_Pool (Pool, Label)
       and then Type_Name (Pool, Types, Control_Type (Objects, Controls, Typed, K)).Len /= 0
       and then Lw.Spans.Same_Bytes (Pool, Type_Name (Pool, Types, Control_Type (Objects, Controls, Typed, K)), Label, False))
   with Pre => Objects'First = 0 and then Controls'First = 0 and then K in 0 .. Typed'Length - 1;

   procedure Data_Items
     (Sections  : Section_Array;
      Pool      : Byte_Array;
      Objects   : Object_Row_Array;
      Types     : Type_Array;
      Pools     : Pool_Array;
      Words     : Word_Array;
      Type_Refs : Type_Ref_Row_Array;
      Controls  : Control_Row_Array;
      Typed     : U32_Array;
      Items     : in out U32_Array;
      Bound     : in out U32_Array;
      Count     : out Length)
   with
     Pre  => Sections'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Typed'First = 0 and then Items'First = 0 and then Bound'First = 0 and then Pool'First = 0 and then Objects'First = 0 and then Type_Refs'First = 0 and then Controls'First = 0
       and then Items'Length >= Typed'Length and then Bound'Length >= Typed'Length,
     Post => Count <= Items'Length
   is
      N          : constant Big := Typed'Length;
      M          : constant Members := Panel_Items (Sections, Types, Pools, Words, Type_Refs);
      Member_Row : U32;
      Named      : Type_Row;
      Has_Label  : Boolean;
      Label      : Span;
      Hit        : Big;
      Positional : Big;
   begin
      if not M.Known then
         for K in 0 .. N - 1 loop
            Items (K) := U32 (N - 1 - K);
         end loop;
         Count := N;
         return;
      end if;
      for K in 0 .. N - 1 loop
         Bound (K) := 0;
      end loop;
      Count := Big'Min (Big (M.Count), Items'Length);
      for I in 0 .. Count - 1 loop
         Items (I) := None;
         Member_Row := At_Index (M.View, Word_At (Words, Big (M.First) + I));
         if Valid (Types, Member_Row) then
            Named := Types (Big (Member_Row));
            if Named.Has_Label = 0 and then Named.Shape = Code (Typedef) and then Big (Named.B) < Types'Length then
               Named := Types (Big (Named.B));
            end if;
            Has_Label := Named.Has_Label /= 0;
            Label := Named.Label;
            Hit := -1;
            Positional := (if I < N and then Bound (N - 1 - I) = 0 then N - 1 - I else -1);
            if Positional >= 0 and then Same_Type (Objects, Controls, Typed, Positional, Member_Row, M.Inline_Pool)
              and then Same_Name (Pool, Types, Objects, Controls, Typed, Positional, Has_Label, Label)
            then
               Hit := Positional;
            else
               for K in reverse 0 .. N - 1 loop
                  if Bound (K) = 0 and then Same_Type (Objects, Controls, Typed, K, Member_Row, M.Inline_Pool)
                    and then Same_Name (Pool, Types, Objects, Controls, Typed, K, Has_Label, Label)
                  then
                     Hit := K;
                     exit;
                  end if;
               end loop;
               if Hit < 0 and then Positional >= 0
                 and then Same_Type (Objects, Controls, Typed, Positional, Member_Row, M.Inline_Pool)
               then
                  Hit := Positional;
               end if;
               if Hit < 0 then
                  for K in reverse 0 .. N - 1 loop
                     if Bound (K) = 0 and then Same_Name (Pool, Types, Objects, Controls, Typed, K, Has_Label, Label) then
                        Hit := K;
                        exit;
                     end if;
                  end loop;
               end if;
            end if;
            if Hit >= 0 then
               Bound (Hit) := 1;
               Items (I) := U32 (Hit);
            end if;
         end if;
      end loop;
   end Data_Items;


   procedure Assign (Controls : in out Control_Row_Array; Typed_Rows : U32_Array; K : Big; Slot : U32) with
     Pre => Typed_Rows'First = 0 and then Controls'First = 0 and then K in 0 .. Typed_Rows'Length - 1
   is
      C : constant Big := Big (Typed_Rows (K));
   begin
      if C < Controls'Length and then Controls (C).Pane_Terminal = None then
         Controls (C).Pane_Terminal := Slot;
      end if;
   end Assign;

   procedure Pane_Terminals
     (Sections   : Section_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Types      : Type_Array;
      Pools      : Pool_Array;
      Words      : Word_Array;
      Type_Refs  : Type_Ref_Row_Array;
      Blocks     : Number_Block_Row_Array;
      Typed      : U32_Array;
      Controls   : in out Control_Row_Array;
      Items      : in out U32_Array;
      Bound      : in out U32_Array)
   is
      Pane       : constant Resolved := Type_Ref (Sections, Pools, Words, Type_Refs, Conp);
      Count      : Big;
      S          : Big;
      Map        : Number_Block_Row;
      W          : U32;
      N_Items    : Length;
      K          : U32;
      Unnumbered : Natural range 0 .. 2 := 0;
      Lone       : Big := 0;
      Hits       : Natural range 0 .. 2;
      Found      : Big;
      R          : Big;
   begin
      if not Pane.Known or else not Valid (Types, Pane.Type_Of)
        or else Types (Big (Pane.Type_Of)).Shape /= Code (Func)
      then
         return;
      end if;
      Count := Big (Types (Big (Pane.Type_Of)).Words_Count);
      S := First_Section (Sections, Cpmp);
      if S >= 0 then
         if Sections (S).Body_Table /= Code (T_Number_Block) or else Big (Sections (S).Head) >= Blocks'Length then
            return;
         end if;
         Map := Blocks (Big (Sections (S).Head));
         Data_Items (Sections, Pool, Objects, Types, Pools, Words, Type_Refs, Controls, Typed, Items, Bound, N_Items);
         for I in 0 .. Count - 1 loop
            if I < Big (Map.Words_Count) then
               W := Word_At (Words, Big (Map.Words_First) + I);
               if W /= Unwired and then W /= None and then Big (W) < N_Items and then Items (Big (W)) /= None
                 and then Big (Items (Big (W))) < Typed'Length
               then
                  K := Items (Big (W));
                  Assign (Controls, Typed, Big (K), U32 (I));
               end if;
            end if;
         end loop;
         return;
      end if;
      for J in Big range 0 .. Typed'Length - 1 loop
         pragma Loop_Invariant (if Unnumbered > 0 then Lone in 0 .. Typed'Length - 1);
         R := Object_Of (Controls, Typed, J);
         if R < Objects'Length and then not Facts (R).Con_Num.Known then
            if Unnumbered < 2 then
               Unnumbered := Unnumbered + 1;
            end if;
            Lone := J;
         end if;
      end loop;
      for I in 0 .. Count - 1 loop
         pragma Loop_Invariant (if Unnumbered > 0 then Lone in 0 .. Typed'Length - 1);
         Hits := 0;
         Found := 0;
         for J in Big range 0 .. Typed'Length - 1 loop
            pragma Loop_Invariant (if Hits > 0 then Found in 0 .. Typed'Length - 1);
            R := Object_Of (Controls, Typed, J);
            if R < Objects'Length and then Facts (R).Con_Num.Known and then Big (Facts (R).Con_Num.Value) = I then
               if Hits < 2 then
                  Hits := Hits + 1;
               end if;
               Found := J;
            end if;
         end loop;
         if Hits = 1 then
            Assign (Controls, Typed, Found, U32 (I));
         elsif Hits = 0 and then I = 0 and then Unnumbered = 1 then
            Assign (Controls, Typed, Lone, 0);
         end if;
      end loop;
   end Pane_Terminals;

   procedure Diagram_Terminals
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Slots      : Slot_Array;
      Nodes      : Node_Row_Array;
      Controls   : in out Control_Row_Array)
   is
      R    : Big;
      Stop : Big;
      Ref  : Big;
      D    : Maybe_Row;
      C    : U32;
   begin
      for N in Nodes'Range loop
         if Nodes (N).Kind = Code (Panel_Terminal_Node) and then Big (Nodes (N).Object) < Objects'Length then
            R := Big (Nodes (N).Object);
            Stop := Big'Min (Big (Facts (R).Ref_End), Ref_Rows'Length);
            for At_Ref in Big (Facts (R).Ref_First) .. Stop - 1 loop
               Ref := Big (Ref_Rows (At_Ref));
               if Ref < References'Length and then References (Ref).Kind = Ref_Value (Dco_Ref) then
                  D := Find (Objects, Key, Order, References (Ref).Target_Oid);
                  if D /= No_Row then
                     C := Slots (D).Control_Of;
                     if C /= None and then Big (C) < Controls'Length then
                        Controls (Big (C)).Diagram_Terminal := U32 (N);
                     end if;
                  end if;
               end if;
            end loop;
         end if;
      end loop;
   end Diagram_Terminals;

   type Pane_Type is record
      Known : Boolean;
      Row   : U32;
      View  : Pool_View;
   end record;

   function Pane_Type_Of
     (Sections : Section_Array; Pools : Pool_Array; Words : Word_Array; Type_Refs : Type_Ref_Row_Array) return Pane_Type
   with
     Pre => Pools'First = 0 and then Words'First = 0 and then Type_Refs'First = 0
   is
      None_Type : constant Pane_Type := (False, None, No_Pool);
      Ref       : Type_Ref_Row;
      P         : Type_Pool_Row;
      W         : U32;
   begin
      for S of Sections loop
         if S.Tag = Conp and then S.Body_Table = Code (T_Type_Ref) and then Big (S.Head) < Type_Refs'Length then
            Ref := Type_Refs (Big (S.Head));
            if Ref.Form = Index_Form then
               for Q of Pools loop
                  if Q.Grammar = Code (Pool_Grammar) then
                     if Ref.Index < 1 or else Ref.Index > Q.Top_Count then
                        return None_Type;
                     end if;
                     W := Word_At (Words, Big (Q.Top_First) + Big (Ref.Index) - 1);
                     return (True, (if W = None or else Big (Q.Types_First) + Big (W) >= Big (None) then None
                                    else Q.Types_First + W), View_Of (Q));
                  end if;
               end loop;
               return None_Type;
            elsif Ref.Form = Pool_Form then
               if Ref.Pool = None or else Big (Ref.Pool) >= Pools'Length then
                  return None_Type;
               end if;
               P := Pools (Big (Ref.Pool));
               if P.Top_Count = 0 then
                  return None_Type;
               end if;
               W := Word_At (Words, Big (P.Top_First));
               return (True, (if W = None or else Big (P.Types_First) + Big (W) >= Big (None) then None
                              else P.Types_First + W), View_Of (P));
            end if;
            return None_Type;
         end if;
      end loop;
      return None_Type;
   end Pane_Type_Of;

   procedure Pane_Slots
     (Sections  : Section_Array;
      Types     : Type_Array;
      Pools     : Pool_Array;
      Words     : Word_Array;
      Type_Refs : Type_Ref_Row_Array;
      Controls  : Control_Row_Array;
      Slots_Out : in out Pane_Slot_Row_Array;
      Made      : out Length;
      Full      : out Boolean)
   is
      Pane : constant Pane_Type := Pane_Type_Of (Sections, Pools, Words, Type_Refs);
      F    : Type_Row;
      W    : U32;
      Row  : U32;
   begin
      Made := 0;
      Full := False;
      if not Pane.Known or else not Valid (Types, Pane.Row) or else Types (Big (Pane.Row)).Shape /= Code (Func) then
         return;
      end if;
      F := Types (Big (Pane.Row));
      for I in 0 .. Big (F.Words_Count) - 1 loop
         pragma Loop_Invariant (Made = I and then Made <= Slots_Out'Length);
         if Made >= Slots_Out'Length then
            Full := True;
            return;
         end if;
         Slots_Out (Made) := (Type_Of => None, Control => None);
         W := Word_At (Words, Big (F.Words_First) + I);
         if W < Pane.View.Types_Count then
            Row := At_Index (Pane.View, W);
            if Valid (Types, Row) and then Types (Big (Row)).Code /= Void_Code then
               Slots_Out (Made).Type_Of := Row;
            end if;
         end if;
         for K in Controls'Range loop
            if Big (Controls (K).Pane_Terminal) = I then
               Slots_Out (Made).Control := U32 (K);
               exit;
            end if;
         end loop;
         Made := Made + 1;
      end loop;
   end Pane_Slots;

end Lw.Pane_Links;
