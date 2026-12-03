<?php
declare(strict_types=1);
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
// El cliente Flutter web de desarrollo utiliza un puerto local variable.
$origin = $_SERVER['HTTP_ORIGIN'] ?? '';
if (preg_match('~^https?://(localhost|127\.0\.0\.1)(:\d+)?$~D', $origin)) {
    header('Access-Control-Allow-Origin: ' . $origin);
    header('Vary: Origin');
    header('Access-Control-Allow-Headers: Content-Type, X-Brasa-Token');
    header('Access-Control-Allow-Methods: GET, POST, OPTIONS');
}
if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') { http_response_code(204); exit; }
class ApiError extends Exception {}
function fail(string $msg, int $status=422): void { throw new ApiError($msg, $status); }
function query(string $sql, array $args=[]): PDOStatement {
    global $db;
    $statement=$db->prepare($sql); $statement->execute($args); return $statement;
}
function integer($value, int $max=999): int {
    if (!is_int($value) || $value<1 || $value>$max) fail('Cantidad fuera de rango.');
    return $value;
}
function field($value, int $max, bool $required=true): string {
    if (!is_string($value) || ($required && trim($value)==='') || preg_match_all('/./us',$value)>$max) fail('Revisa los campos de texto.');
    return trim($value);
}
function allow(array $staff, array $roles): void {
    if (!in_array($staff['role'],$roles,true)) fail('Tu perfil no tiene acceso a esta operación.',403);
}
require __DIR__.'/catalog.php';
function available(): array {
    return query("SELECT i.*, EXISTS(SELECT 1 FROM inventory_only io WHERE io.ingredient_id=i.id)::int stock_only, EXISTS(SELECT 1 FROM product_specs ps WHERE ps.stock_id=i.id)::int packaged, EXISTS(SELECT 1 FROM burger_defaults d WHERE d.ingredient_id=i.id)::int burger_default, COALESCE(v.cents,0) deduction, COALESCE(r.qty,0) reserved, i.stock-COALESCE(r.qty,0) available
      FROM ingredients i LEFT JOIN ingredient_values v ON v.ingredient_id=i.id LEFT JOIN (SELECT oi.ingredient_id,SUM(oi.qty) qty FROM order_ingredients oi JOIN orders o ON o.id=oi.order_id WHERE o.status='Pendiente' GROUP BY oi.ingredient_id) r ON r.ingredient_id=i.id WHERE NOT EXISTS (SELECT 1 FROM archived_ingredients a WHERE a.ingredient_id=i.id) ORDER BY i.id")->fetchAll();
}
function snapshot(array $staff): array {
    $ingredients=available();
    $products=query('SELECT p.*,f.form,s.stock_id,COALESCE(s.volume,\'\') volume,COALESCE(s.temperature,\'Ambas\') temperature FROM products p JOIN product_forms f ON f.product_id=p.id LEFT JOIN product_specs s ON p.id=s.product_id WHERE p.category IS NOT NULL ORDER BY p.id')->fetchAll();
    $recipes=query('SELECT r.* FROM recipes r JOIN products p ON p.id=r.product_id WHERE p.category IS NOT NULL ORDER BY product_id,ingredient_id')->fetchAll();
    $filter=$staff['role']==='cocina' ? "WHERE status IN ('Pendiente','En preparación','Listo')" : '';
    $orders=query("SELECT id,customer,channel,note,status,total,created_at,delivered_at,cancelled_at FROM orders $filter ORDER BY id DESC")->fetchAll();
    $index=array_flip(array_column($orders,'id'));
    foreach ($orders as &$order) $order['lines']=[];
    unset($order);
    foreach(query("SELECT l.* FROM order_lines l JOIN orders o ON o.id=l.order_id $filter ORDER BY l.id") as $line) $orders[$index[$line['order_id']]]['lines'][]=$line;
    return ['addons'=>query('SELECT * FROM available_burger_addons ORDER BY ingredient_id')->fetchAll(),'categories'=>query('SELECT c.*,t.form FROM menu_categories c JOIN category_types t USING(name) ORDER BY name')->fetchAll(),'options'=>query('SELECT p.id product_id,a.* FROM products p JOIN product_forms t ON t.product_id=p.id CROSS JOIN available_burger_addons a WHERE t.form=\'burger\' AND p.category IS NOT NULL AND a.enabled=1 ORDER BY p.id,a.ingredient_id')->fetchAll(),'products'=>$products,'recipes'=>$recipes,'ingredients'=>$ingredients,'orders'=>$orders,'today'=>date('Y-m-d'),'extra_price'=>400];
}
function createOrder(array $body, array $staff): array {
    allow($staff,['admin','caja']);
    $customer=field($body['customer']??'',60);
    if (preg_match('/^[0-9]+$/D',$customer)) $customer=field('Mesa '.$customer,60);
    $channel=$body['channel']??''; if (!in_array($channel,['Salón','Para llevar'],true)) fail('Modalidad inválida.');
    $note=field($body['note']??'',180,false);
    $items=$body['items']??null;
    if (!is_array($items) || !count($items) || count($items)>50) fail('Añade productos al pedido.');
    $needs=[]; $lines=[]; $total=0;
    foreach ($items as $item) {
        $id=integer($item['id']??null,PHP_INT_MAX); $qty=integer($item['qty']??null,99);
        $product=query('SELECT p.*,t.form,s.temperature FROM products p JOIN product_forms t ON t.product_id=p.id LEFT JOIN product_specs s ON s.product_id=p.id JOIN menu_categories c ON p.category=c.name WHERE p.id=? AND c.visible=1',[$id])->fetch();
        if (!$product) fail('Producto desconocido.');
        $extra=$item['extra']??false;
        if (!is_bool($extra) || ($extra && $product['category']!=='Hamburguesas')) fail('Modificación inválida.');
        $selected=$item['options']??($extra?[2]:[]);
        if (!is_array($selected) || count($selected)>100) fail('Opciones inválidas.');
        $price=(int)$product['price']; $details=[];
        $removed=$item['removed']??[];
        if (!is_array($removed) || count($removed)>100) fail('Ingredientes retirados inválidos.');
        foreach($removed as $k) integer($k,PHP_INT_MAX);
        if ($product['form']!=='burger' && ($removed || $selected)) fail('Este producto se vende por unidad.');
        $temp=$item['temperature']??'';
        if ($temp!=='' && ($product['form']!=='drink' || !in_array($temp,['Helada','Sin helar'],true) || !in_array($product['temperature']??'Ambas',['Ambas',$temp],true))) fail('Temperatura inválida.');
        $omitted=[]; $remaining=0;
        foreach(query('SELECT r.ingredient_id,r.qty,i.name,COALESCE(v.cents,0) deduction FROM recipes r JOIN ingredients i ON i.id=r.ingredient_id LEFT JOIN ingredient_values v ON v.ingredient_id=i.id WHERE product_id=? ORDER BY i.id',[$id]) as $r) {
            $k=(int)$r['ingredient_id'];
            if (in_array($k,$removed,true)) {
                $price-=$r['qty']*$r['deduction'];
                $details[]='Sin '.$r['name']; $omitted[]=$k;
                continue;
            }
            $remaining++; $needs[$k]=($needs[$k]??0)+$qty*$r['qty'];
            $details[]=$r['qty'].' × '.$r['name'];
        }
        if (count($omitted)!==count($removed)) fail('La receta cambió.',409);
        if (!$remaining && !$selected) fail('Selecciona al menos un ingrediente.');
        $price=max(0,$price);
        $seen=[];
        foreach($selected as $option) {
            $k=integer(is_array($option)?($option['id']??null):$option,PHP_INT_MAX);
            $units=is_array($option)?integer($option['qty']??null,99):1;
            if (isset($seen[$k])) fail('Opción repetida.');
            $seen[$k]=true;
            $o=query('SELECT m.kind,m.price,i.name FROM available_burger_addons m JOIN ingredients i ON i.id=m.ingredient_id WHERE enabled=1 AND ingredient_id=?',[$k])->fetch();
            if (!$o) fail('La opción cambió. Revisa la comanda.',409);
            if ($o['kind']==='Crema' && $units!==1) fail('Selecciona cada crema una sola vez.');
            $details[]=$o['kind'].' · '.($units>1?$units.' × ':'').$o['name']; $price+=(int)$o['price']*$units;
            if ($o['kind']!=='Crema') { $needs[$k]=($needs[$k]??0)+$qty*$units; $remaining++; }
        }
        if (!$remaining) fail('Selecciona al menos un ingrediente o extra.');
        if ($temp!=='') $details[]=$temp;
        $label=$product['name'].' · '.implode(', ',$details);
        if (isset($item['label']) && ($item['label']!==$label || $item['price']!==$price)) fail('La carta cambió. Revisa la comanda.',409);
        $lines[]=[$id,$label,$qty,$price];
        $total+=$qty*$price;
    }
    $shortages=[];
    foreach(available() as $i) {
        $needed=$needs[$i['id']]??0;
        if ($needed>$i['available']) $shortages[]=$i['name'].' (requiere '.$needed.', disponible '.$i['available'].')';
    }
    if ($shortages) fail('Stock insuficiente: '.implode('; ',$shortages).'. Vuelve al pedido para ajustar las unidades.',409);
    $id=(int)query("INSERT INTO orders(customer,note,channel,status,total,created_at,staff_id) VALUES(?,?,?,'Pendiente',?,NOW(),?) RETURNING id",[$customer,$note,$channel,$total,$staff['id']])->fetchColumn();
    foreach($lines as $l) query('INSERT INTO order_lines(order_id,product_id,label,qty,price) VALUES(?,?,?,?,?)',array_merge([$id],$l));
    foreach($needs as $k=>$qty) query('INSERT INTO order_ingredients VALUES(?,?,?)',[$id,$k,$qty]);
    return ['message'=>"Pedido #$id enviado a cocina.",'id'=>$id];
}
function changeStatus(array $b,array $staff): array {
    $id=integer($b['id']??null,PHP_INT_MAX); $next=$b['status']??'';
    $roleMap=['Cancelado'=>['admin','caja'],'En preparación'=>['admin','cocina'],'Listo'=>['admin','cocina'],'Entregado'=>['admin','caja']];
    allow($staff,$roleMap[$next]??[]);
    $old=query('SELECT status FROM orders WHERE id=? FOR UPDATE',[$id])->fetchColumn();
    $valid=['Pendiente'=>['Cancelado','En preparación'],'En preparación'=>['Listo'],'Listo'=>['Entregado']];
    if (!in_array($next,$valid[$old]??[],true)) fail('El pedido ya cambió de estado. Actualiza la lista.',409);
    if ($next==='En preparación') {
        foreach(query('SELECT ingredient_id,qty FROM order_ingredients WHERE order_id=?',[$id])->fetchAll() as $r) {
            $qty=$r['qty']; $k=$r['ingredient_id'];
            query('UPDATE ingredients SET stock=stock-? WHERE id=?',[$qty,$k]);
            query("INSERT INTO movements(ingredient_id,delta,reason,order_id,staff_id,created_at) VALUES(?,?,'Preparación',?,?,NOW())",[$k,-$qty,$id,$staff['id']]);
        }
    }
    query("UPDATE orders SET status=?,delivered_at=CASE WHEN ?='Entregado' THEN NOW() END,cancelled_at=CASE WHEN ?='Cancelado' THEN NOW() END WHERE id=?",[$next,$next,$next,$id]);
    return ['message'=>"Pedido #$id · $next"];
}
function mutate(string $action,array $b,array $staff): array {
    global $db;
    $key=$b['request_key']??'';
    if (!is_string($key)||!preg_match('/^[a-f0-9-]{32,36}$/D',$key)) fail('Falta el identificador de operación.');
    $hash=hash('sha256',$action.json_encode($b));
    $db->beginTransaction();
    // Serializa cambios de stock y reservas en el mismo orden para todas las cajas.
    query('SELECT id FROM ingredients ORDER BY id FOR UPDATE')->fetchAll();
    $prior=query('SELECT * FROM requests WHERE staff_id=? AND request_key=?',[$staff['id'],$key])->fetch();
    if ($prior) {
        if ($prior['payload_hash']!==$hash) fail('Identificador reutilizado con otros datos.',409);
        $db->commit(); return json_decode($prior['response'],true);
    }
    if ($action==='order') $result=createOrder($b,$staff);
    elseif ($action==='status') $result=changeStatus($b,$staff);
    elseif (in_array($action,['ingredient','removeIngredient','product','removeProduct','removeExtra','removeStockItem','category','removeCategory','stockMinimum','stockItem','stockUse'],true)) $result=catalogSave($action,$b,$staff);
    else {
        allow($staff,['admin']); $id=integer($b['id']??null,PHP_INT_MAX); $qty=integer($b['qty']??null,9999);
        if (!query('SELECT id FROM ingredients WHERE id=? AND id NOT IN (SELECT ingredient_id FROM archived_ingredients)',[$id])->fetchColumn()) fail('Insumo desconocido.');
        query('UPDATE ingredients SET stock=stock+? WHERE id=?',[$qty,$id]);
        query("INSERT INTO movements(ingredient_id,delta,reason,staff_id,created_at) VALUES(?,?,'Reposición',?,NOW())",[$id,$qty,$staff['id']]);
        $result=['message'=>'Reposición registrada.'];
    }
    query('INSERT INTO requests VALUES(?,?,?,?)',[$staff['id'],$key,$hash,json_encode($result)]);
    $db->commit(); return $result;
}
try {
    date_default_timezone_set('America/Lima');
    $cfg=require __DIR__.'/config.php';
    $options=[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC,PDO::ATTR_EMULATE_PREPARES=>false];
    $db=new PDO("pgsql:host={$cfg['host']};port={$cfg['port']};dbname={$cfg['database']};sslmode=verify-full;sslrootcert=/etc/ssl/certs/ca-certificates.crt",$cfg['user'],$cfg['password'],$options);
    $db->exec("SET search_path TO brasa_caja");
    $db->exec("SET TIME ZONE 'America/Lima'");
    $action=$_GET['action']??'health';
    $get=in_array($action,['health','state'],true);
    if ($_SERVER['REQUEST_METHOD']!==($get?'GET':'POST')) fail('Método inválido.',405);
    $b=$get?[]:json_decode(file_get_contents('php://input'),true);
    if (!is_array($b)) fail('Envía un objeto JSON.',400);
    if ($action==='health') {query('SELECT id FROM staff LIMIT 1'); $result=['service'=>'Brasa Caja','status'=>'ok'];}
    elseif ($action==='login') {
        $u=query('SELECT * FROM staff WHERE username=?',[field($b['user']??'',40)])->fetch();
        if (!$u || !password_verify(field($b['password']??'',100),$u['password_hash'])) fail('Usuario o contraseña incorrectos.',401);
        $token=bin2hex(random_bytes(32)); query("INSERT INTO sessions VALUES(?,?,NOW()+INTERVAL '12 hours')",[hash('sha256',$token),$u['id']]);
        $result=['token'=>$token,'name'=>$u['display_name'],'role'=>$u['role']];
    } else {
        $hash=hash('sha256',$_SERVER['HTTP_X_BRASA_TOKEN']??'');
        $staff=query('SELECT u.* FROM staff u JOIN sessions s ON u.id=s.staff_id WHERE s.token_hash=? AND s.expires_at>NOW()',[$hash])->fetch();
        if (!$staff) fail('Inicia sesión de nuevo.',401);
        if ($action==='state') { $db->beginTransaction(); $result=snapshot($staff); $db->commit(); }
        elseif ($action==='logout') {query('DELETE FROM sessions WHERE token_hash=?',[$hash]); $result=['message'=>'Sesión cerrada.'];}
        elseif (in_array($action,['order','status','restock','ingredient','removeIngredient','product','removeProduct','removeExtra','removeStockItem','category','removeCategory','stockMinimum','stockItem','stockUse'],true)) $result=mutate($action,$b,$staff);
        else fail('Ruta desconocida.',404);
    }
    echo json_encode($result,JSON_THROW_ON_ERROR|JSON_UNESCAPED_UNICODE);
} catch(Throwable $e) {
    if (isset($db) && $db->inTransaction()) $db->rollBack();
    if (!($e instanceof ApiError)) error_log($e->getMessage());
    http_response_code($e instanceof ApiError?$e->getCode():500);
    echo json_encode(['error'=>$e instanceof ApiError?$e->getMessage():'No se pudo completar la operación. Revisa la conexión y la importación SQL.'],JSON_UNESCAPED_UNICODE);
}
